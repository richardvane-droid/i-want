import Foundation
import IWantCore
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    @Published var state: MonitoringState
    @Published var isRefreshing = false
    @Published var lastError: String?
    @Published var categoryFilter: ProductCategory?
    @Published var selectedProductID: String?
    @Published private(set) var configuredCredentialAccounts: Set<String> = []
    @Published private(set) var conversationAutomationQueue = ConversationAutomationQueue()
    @Published private(set) var activeConversationAutomationTaskID: String?
    @Published private(set) var conversationAutomationNotice: String?

    private var store: StateStore
    private var engine: LiveMonitoringService
    private var schedulerTask: Task<Void, Never>?
    private var lastConversationAutomationPollAt: Date?

    init() {
        do {
            let store = try StateStore()
            self.store = store
            self.engine = LiveMonitoringService(store: store)
            self.state = try store.load()
        } catch {
            let fallback = StateStore(paths: DataPaths(
                root: FileManager.default.temporaryDirectory
                    .appendingPathComponent("IWant-Fallback", isDirectory: true)
            ))
            self.store = fallback
            self.engine = LiveMonitoringService(store: fallback)
            self.state = DefaultCatalog.makeState()
            self.lastError = error.localizedDescription
        }
        reloadCredentialStatus()
        reloadConversationAutomationQueue()
        schedulerTask = Task { @MainActor [weak self] in
            await self?.schedulerLoop()
        }
    }

    var latestReport: RollingReport? {
        state.reports.max(by: { $0.generatedAt < $1.generatedAt })
    }

    var statusSymbol: String {
        if isRefreshing { return "arrow.triangle.2.circlepath" }
        if latestReport?.verifiedOpportunityCount ?? 0 > 0 { return "tag.fill" }
        if latestReport?.updatedProductCount ?? 0 > 0 { return "sparkles" }
        return "binoculars"
    }

    var displayedProducts: [TrackedProduct] {
        state.products.filter {
            categoryFilter == nil || $0.category == categoryFilter
        }
    }

    var productLocatorCatalog: [TrackedProduct] {
        var productsByID = Dictionary(
            uniqueKeysWithValues: DefaultCatalog.products.map { ($0.id, $0) }
        )
        for product in state.products {
            productsByID[product.id] = product
        }
        return productsByID.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastError = nil
        let engine = self.engine
        Task {
            do {
                let result = try await Task.detached {
                    try await engine.run()
                }.value
                state = result.state
                reloadConversationAutomationQueue()
                isRefreshing = false
                await sendNotificationIfNeeded(result.report)
            } catch {
                lastError = error.localizedDescription
                isRefreshing = false
            }
        }
    }

    func reload() {
        do {
            state = try store.load()
            reloadConversationAutomationQueue()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func saveSettings() {
        do {
            UserDefaults.standard.set(
                state.settings.localDataDirectory,
                forKey: "IWantLocalDataDirectory"
            )
            try store.save(state)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    @discardableResult
    func saveProduct(
        originalID: String?,
        input: TrackedProductInput,
        preferredID: String? = nil
    ) -> String? {
        do {
            var updatedState = state
            let product: TrackedProduct
            if let originalID {
                product = try WatchlistEditor.update(
                    productID: originalID,
                    with: input,
                    in: &updatedState
                )
            } else if let preferredID,
                      var template = DefaultCatalog.products.first(
                        where: { $0.id == preferredID }
                      ),
                      !updatedState.products.contains(where: { $0.id == preferredID }) {
                let now = Date()
                template.enabled = input.enabled
                template.firstBaselinePending = input.marketplaceEnabled
                template.createdAt = now
                template.updatedAt = now
                updatedState.products.append(template)
                product = try WatchlistEditor.update(
                    productID: preferredID,
                    with: input,
                    in: &updatedState,
                    now: now
                )
            } else {
                product = try WatchlistEditor.add(
                    input,
                    preferredID: preferredID,
                    to: &updatedState
                )
            }
            let issues = StateValidator.validate(updatedState)
            guard !issues.contains(where: { $0.severity == .error }) else {
                lastError = "商品信息未通过校验"
                return nil
            }
            try store.save(updatedState)
            state = updatedState
            selectedProductID = product.id
            lastError = nil
            return product.id
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func deleteProduct(id: String) -> Bool {
        do {
            var updatedState = state
            try WatchlistEditor.delete(productID: id, from: &updatedState)
            try store.save(updatedState)
            state = updatedState
            if selectedProductID == id {
                selectedProductID = nil
            }
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func importManualListing(
        productID: String,
        variantID: String,
        title: String,
        description: String,
        priceText: String,
        urlText: String,
        sellerID: String,
        isWholeProductPrice: Bool
    ) -> Bool {
        do {
            guard let product = state.products.first(where: { $0.id == productID }),
                  let price = Decimal(
                      string: priceText.trimmingCharacters(in: .whitespacesAndNewlines),
                      locale: Locale(identifier: "en_US_POSIX")
                  ),
                  let url = URL(
                      string: urlText.trimmingCharacters(in: .whitespacesAndNewlines)
                  )
            else {
                throw ManualMarketplaceError.invalidPrice
            }
            let now = Date()
            let listing = try ManualMarketplaceService.makeListing(
                product: product,
                variantID: variantID,
                title: title,
                description: description,
                priceCNY: price,
                listingURL: url,
                sellerID: sellerID,
                isWholeProductPrice: isWholeProductPrice,
                now: now
            )
            let result = try MonitoringEngine(store: store).run(
                productID: productID,
                now: now,
                additionalBatch: IngestionBatch(listings: [listing])
            )
            state = result.state
            reloadConversationAutomationQueue()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func recordSellerReply(
        listingID: String,
        reply: String,
        confirmsExactProduct: Bool,
        confirmsWholeProductPrice: Bool,
        confirmsKeyStatus: Bool,
        supportsPlatformProtection: Bool
    ) -> Bool {
        do {
            guard let listing = state.listings.first(where: { $0.id == listingID }) else {
                lastError = "找不到该挂牌"
                return false
            }
            let now = Date()
            let conversation = try ManualMarketplaceService.recordReply(
                listing: listing,
                existingConversation: state.sellerConversations.first {
                    $0.listingID == listingID
                },
                allConversations: state.sellerConversations,
                reply: reply,
                confirmsExactProduct: confirmsExactProduct,
                confirmsWholeProductPrice: confirmsWholeProductPrice,
                confirmsKeyStatus: confirmsKeyStatus,
                supportsPlatformProtection: supportsPlatformProtection,
                now: now
            )
            let result = try MonitoringEngine(store: store).run(
                productID: listing.productID,
                now: now,
                additionalBatch: IngestionBatch(
                    listings: [listing],
                    sellerConversations: [conversation]
                )
            )
            state = result.state
            reloadConversationAutomationQueue()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func recordSellerFollowUp(listingID: String) -> Bool {
        do {
            guard let listing = state.listings.first(where: { $0.id == listingID }) else {
                lastError = "找不到该挂牌"
                return false
            }
            let now = Date()
            let conversation = try ManualMarketplaceService.recordFollowUp(
                listing: listing,
                conversation: state.sellerConversations.first {
                    $0.listingID == listingID
                },
                now: now
            )
            let result = try MonitoringEngine(store: store).run(
                productID: listing.productID,
                now: now,
                additionalBatch: IngestionBatch(
                    listings: [listing],
                    sellerConversations: [conversation]
                )
            )
            state = result.state
            reloadConversationAutomationQueue()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func enqueueConversationAutomation(listingID: String) {
        do {
            conversationAutomationQueue = try ConversationAutomationService(
                stateStore: store
            ).enqueue(listingID: listingID)
            conversationAutomationNotice = "已加入闲鱼自动会话队列"
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func openXianyuAutomationLogin() {
        guard activeConversationAutomationTaskID == nil else { return }
        activeConversationAutomationTaskID = "xianyu-login"
        conversationAutomationNotice =
            "请在打开的闲鱼官方窗口中本人扫码或输入验证码；助手不会代勾协议。"
        let paths = store.paths
        Task {
            do {
                let event = try await Task.detached {
                    try ConversationAutomationRunner.execute(
                        mode: .login,
                        paths: paths
                    )
                }.value
                conversationAutomationNotice = event.detail
                activeConversationAutomationTaskID = nil
                reloadConversationAutomationQueue()
                lastError = nil
            } catch {
                activeConversationAutomationTaskID = nil
                lastError = error.localizedDescription
            }
        }
    }

    func runConversationAutomation(
        taskID: String,
        mode: ConversationAutomationRunnerMode? = nil
    ) {
        guard activeConversationAutomationTaskID == nil else { return }
        do {
            let service = ConversationAutomationService(stateStore: store)
            conversationAutomationQueue = try service.refresh()
            guard let task = conversationAutomationQueue.tasks.first(where: {
                $0.id == taskID
            }) else {
                throw ConversationAutomationError.taskNotFound
            }
            let selectedMode = mode
                ?? (task.status == .waitingForReply ? .poll : .run)
            activeConversationAutomationTaskID = taskID
            conversationAutomationNotice = selectedMode == .poll
                ? "正在闲鱼官方会话中检查新回复……"
                : "浏览器会自动填入草稿；核对后请由你在闲鱼页面点击发送。"
            let paths = store.paths
            Task {
                do {
                    let event = try await Task.detached {
                        try ConversationAutomationRunner.execute(
                            mode: selectedMode,
                            task: task,
                            paths: paths
                        )
                    }.value
                    let result = try ConversationAutomationService(
                        stateStore: store
                    ).apply(event)
                    conversationAutomationQueue = result.queue
                    state = result.state
                    conversationAutomationNotice = event.detail
                    activeConversationAutomationTaskID = nil
                    lastError = nil
                    if event.outcome == .replyCaptured {
                        await sendConversationReplyNotification(task: task)
                    }
                } catch {
                    activeConversationAutomationTaskID = nil
                    lastError = error.localizedDescription
                }
            }
        } catch {
            activeConversationAutomationTaskID = nil
            lastError = error.localizedDescription
        }
    }

    func clearLoginStateAndCache() {
        do {
            try KeychainVault().clearAll()
            reloadCredentialStatus()
            engine = LiveMonitoringService(store: store)
            state.sourceFailures = []
            try store.save(state)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func saveRedditCredentials(
        clientID: String,
        clientSecret: String,
        refreshToken: String
    ) {
        let values = [
            "reddit-client-id": clientID,
            "reddit-client-secret": clientSecret,
            "reddit-refresh-token": refreshToken
        ].mapValues {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard values.values.allSatisfy({ !$0.isEmpty }) else {
            lastError = "请完整填写 Reddit Client ID、Client Secret 和 Refresh Token"
            return
        }
        do {
            let vault = KeychainVault()
            for account in RedditOAuthCredentials.requiredAccounts {
                if let value = values[account] {
                    try vault.set(value, account: account)
                }
            }
            reloadCredentialStatus()
            engine = LiveMonitoringService(store: store)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func removeRedditCredentials() {
        do {
            let vault = KeychainVault()
            for account in RedditOAuthCredentials.requiredAccounts {
                try vault.remove(account: account)
            }
            reloadCredentialStatus()
            engine = LiveMonitoringService(store: store)
            state.sourceFailures.removeAll { $0.sourceName == "reddit-community" }
            try store.save(state)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func exportConfiguration(to url: URL) {
        do {
            try ConfigurationIO.export(state: state, to: url)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func importConfiguration(from url: URL) {
        do {
            let imported = try ConfigurationIO.importing(from: url, into: state)
            let issues = StateValidator.validate(imported)
            guard !issues.contains(where: { $0.severity == .error }) else {
                lastError = "导入配置未通过校验"
                return
            }
            state = imported
            UserDefaults.standard.set(
                imported.settings.localDataDirectory,
                forKey: "IWantLocalDataDirectory"
            )
            try store.save(state)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func schedulerLoop() async {
        while !Task.isCancelled {
            let now = Date()
            if shouldRunScheduledRefresh(at: now) {
                refresh()
            }
            pollNextConversationTaskIfNeeded(at: now)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    private func reloadCredentialStatus() {
        let vault = KeychainVault()
        configuredCredentialAccounts = Set(
            RedditOAuthCredentials.requiredAccounts.filter {
                (try? vault.string(account: $0))?.isEmpty == false
            }
        )
    }

    private func reloadConversationAutomationQueue() {
        do {
            conversationAutomationQueue = try ConversationAutomationService(
                stateStore: store
            ).refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func pollNextConversationTaskIfNeeded(at now: Date) {
        guard activeConversationAutomationTaskID == nil,
              now.timeIntervalSince(lastConversationAutomationPollAt ?? .distantPast)
                >= 15 * 60,
              let task = conversationAutomationQueue.tasks.first(where: {
                  $0.status == .waitingForReply
              })
        else { return }
        lastConversationAutomationPollAt = now
        runConversationAutomation(taskID: task.id, mode: .poll)
    }

    private func shouldRunScheduledRefresh(at now: Date) -> Bool {
        let settings = state.settings
        guard let zone = TimeZone(identifier: settings.scheduleTimeZoneID) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let target = settings.scheduleHour * 60 + settings.scheduleMinute
        guard minutes >= target else { return false }
        if let last = state.lastSuccessfulRunAt, calendar.isDate(last, inSameDayAs: now) {
            return false
        }
        return true
    }

    private func sendNotificationIfNeeded(_ report: RollingReport) async {
        guard state.settings.notificationLevel != .off else { return }
        let hasImportantUpdate = report.productLines.contains { line in
            line.hasUpdate && (line.text.contains("｜A级｜") || line.text.contains("｜B级｜"))
        }
        let hasRisk = state.riskAlerts.contains {
            $0.resolvedAt == nil && Date().timeIntervalSince($0.createdAt) < 10 * 60
        }
        let sourceImpact = state.sourceFailures.contains {
            $0.affectsMonitoring && $0.consecutiveCount >= 2
        }
        guard hasImportantUpdate
                || report.verifiedOpportunityCount > 0
                || hasRisk
                || sourceImpact
        else { return }

        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        let content = UNMutableNotificationContent()
        content.title = "I want 行情更新"
        content.body = report.conclusion
        let request = UNNotificationRequest(
            identifier: report.id,
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }

    private func sendConversationReplyNotification(
        task: ConversationAutomationTask
    ) async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        let content = UNMutableNotificationContent()
        content.title = "闲鱼卖家有新回复"
        content.body =
            "已自动导入 \(task.kind.displayName) 回复，请核验型号、价格和保障条件。"
        let request = UNNotificationRequest(
            identifier: "xianyu-reply-\(task.id)-\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}
