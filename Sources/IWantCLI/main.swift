import Foundation
import IWantCore

@main
struct IWantCLI {
    static func main() async {
        do {
            try await run()
        } catch {
            FileHandle.standardError.write(Data("错误：\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func run() async throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            print(usage)
            return
        }
        let store = try StateStore()

        switch command {
        case "watchlist":
            try watchlist(Array(arguments.dropFirst()), store: store)
        case "run":
            let productID = option("--product", in: arguments)
            let result = try await LiveMonitoringService(store: store).run(
                productID: productID,
                collectNetworkSources: !arguments.contains("--offline")
            )
            print(result.report.body)
            print("\n已保存：\(result.reportURL.path)")
        case "source":
            try await source(Array(arguments.dropFirst()), store: store)
        case "credential":
            try credential(Array(arguments.dropFirst()))
        case "report":
            try report(Array(arguments.dropFirst()), store: store)
        case "market":
            try await market(Array(arguments.dropFirst()), store: store)
        case "seller":
            try seller(Array(arguments.dropFirst()), store: store)
        case "state":
            try validateState(Array(arguments.dropFirst()), store: store)
        case "app":
            try app(Array(arguments.dropFirst()))
        case "help", "--help", "-h":
            print(usage)
        default:
            throw CLIError.usage("未知命令：\(command)\n\n\(usage)")
        }
    }

    private static func credential(_ arguments: [String]) throws {
        guard let action = arguments.first else {
            throw CLIError.usage("用法：i-want credential <status|set|remove>")
        }
        let vault = KeychainVault()
        let allowed = Set(RedditOAuthCredentials.requiredAccounts)
        switch action {
        case "status":
            for account in RedditOAuthCredentials.requiredAccounts {
                let exists = try vault.data(account: account) != nil
                print("\(account)\t\(exists ? "已配置" : "未配置")")
            }
            let ready = try RedditOAuthCredentials.load(from: vault) != nil
            print("reddit-community\t\(ready ? "可启用" : "等待获批 OAuth 凭据")")
        case "set":
            guard arguments.count >= 2, allowed.contains(arguments[1]) else {
                throw CLIError.usage(
                    "用法：IWANT_CREDENTIAL_VALUE=<值> i-want credential set "
                    + "<\(allowed.sorted().joined(separator: "|"))>"
                )
            }
            guard let value = option("--value", in: arguments)
                ?? ProcessInfo.processInfo.environment["IWANT_CREDENTIAL_VALUE"],
                !value.isEmpty
            else {
                throw CLIError.usage(
                    "请通过临时环境变量 IWANT_CREDENTIAL_VALUE 提供值，避免写入配置文件"
                )
            }
            try vault.set(value, account: arguments[1])
            print("已安全写入 Keychain：\(arguments[1])")
        case "remove":
            guard arguments.count >= 2, allowed.contains(arguments[1]) else {
                throw CLIError.usage("用法：i-want credential remove <account>")
            }
            try vault.remove(account: arguments[1])
            print("已从 Keychain 删除：\(arguments[1])")
        default:
            throw CLIError.usage("未知 credential 操作：\(action)")
        }
    }

    private static func source(_ arguments: [String], store: StateStore) async throws {
        guard let action = arguments.first else {
            throw CLIError.usage("用法：i-want source <list|check>")
        }
        let state = try store.load()
        switch action {
        case "list":
            let liveIDs = Set(BuiltInSourceModules.live.map(\.id))
            for module in BuiltInSourceModules.all {
                let stateText: String
                if state.settings.suspendedSourceModules.contains(module.id) {
                    stateText = "暂停"
                } else if liveIDs.contains(module.id) {
                    stateText = "在线"
                } else {
                    stateText = "待授权/人工"
                }
                print("\(module.id)\t\(stateText)\t\(module.displayName)")
            }
            let redditReady = try RedditOAuthCredentials.load(from: KeychainVault()) != nil
            print(
                "reddit-community\t"
                    + "\(redditReady ? "在线" : "待OAuth授权")\tReddit Data API"
            )
        case "check":
            let batch = try await LiveMonitoringService(store: store).collect()
            let successes = batch.sourceSuccesses ?? []
            for sourceID in successes.sorted() {
                let matches = batch.updates.filter {
                    $0.evidence.contains(where: { $0.independentSourceKey == sourceID })
                }.count
                print("✓ \(sourceID)\t连接成功\t匹配 \(matches) 条")
            }
            for failure in batch.sourceFailures {
                print("✗ \(failure.sourceName)\t\(failure.message)")
            }
            if !batch.sourceFailures.isEmpty {
                throw CLIError.sourceCheckFailed(batch.sourceFailures.count)
            }
        default:
            throw CLIError.usage("未知 source 操作：\(action)")
        }
    }

    private static func watchlist(_ arguments: [String], store: StateStore) throws {
        guard let action = arguments.first else {
            throw CLIError.usage("用法：i-want watchlist <list|add|disable|import|export>")
        }
        var state = try store.load()
        switch action {
        case "list":
            for product in state.products {
                let enabled = product.enabled ? "启用" : "暂停"
                let market = product.marketplaceEnabled ? "闲鱼" : "不监控闲鱼"
                print("\(product.id)\t\(enabled)\t\(product.category.displayName)\t\(market)\t\(product.name)")
            }
        case "add":
            guard let id = option("--id", in: arguments),
                  let name = option("--name", in: arguments)
            else {
                throw CLIError.usage(
                    "用法：i-want watchlist add --id <稳定ID> --name <名称> "
                    + "[--category upcoming|released|discontinued] [--marketplace]"
                )
            }
            guard !state.products.contains(where: { $0.id == id }) else {
                throw CLIError.usage("产品ID已存在：\(id)")
            }
            let categoryRaw = option("--category", in: arguments) ?? "upcoming"
            guard let category = ProductCategory(rawValue: categoryRaw) else {
                throw CLIError.usage("无效分类：\(categoryRaw)")
            }
            let marketplace = arguments.contains("--marketplace")
            let now = Date()
            state.products.append(TrackedProduct(
                id: id,
                name: name,
                category: category,
                marketplaceEnabled: marketplace,
                variants: [
                    ProductVariant(
                        id: "default",
                        name: "默认型号",
                        priceStatus: marketplace ? .marketplace : .unannounced
                    )
                ],
                firstBaselinePending: marketplace,
                createdAt: now,
                updatedAt: now
            ))
            try store.save(state)
            print("已添加：\(name)（\(id)）\(marketplace ? "，首次二手基线待建立" : "")")
        case "disable":
            guard arguments.count >= 2 else {
                throw CLIError.usage("用法：i-want watchlist disable <product-id>")
            }
            let id = arguments[1]
            guard let index = state.products.firstIndex(where: { $0.id == id }) else {
                throw CLIError.usage("找不到产品：\(id)")
            }
            state.products[index].enabled = false
            state.products[index].updatedAt = Date()
            try store.save(state)
            print("已暂停：\(state.products[index].name)")
        case "export":
            let path = arguments.dropFirst().first
                ?? FileManager.default.currentDirectoryPath + "/watchlist.json"
            let url = URL(fileURLWithPath: path)
            try ConfigurationIO.export(state: state, to: url)
            print("已导出无凭据配置：\(url.path)")
        case "import":
            guard arguments.count >= 2 else {
                throw CLIError.usage("用法：i-want watchlist import <watchlist.json>")
            }
            state = try ConfigurationIO.importing(
                from: URL(fileURLWithPath: arguments[1]),
                into: state
            )
            let issues = StateValidator.validate(state)
            guard !issues.contains(where: { $0.severity == .error }) else {
                throw CLIError.validationFailed
            }
            try store.save(state)
            print("已导入 \(state.products.count) 个产品")
        default:
            throw CLIError.usage("未知 watchlist 操作：\(action)")
        }
    }

    private static func report(_ arguments: [String], store: StateStore) throws {
        guard let action = arguments.first else {
            throw CLIError.usage("用法：i-want report <latest|export>")
        }
        let state = try store.load()
        guard let latest = state.reports.max(by: { $0.generatedAt < $1.generatedAt }) else {
            throw CLIError.usage("还没有简报，请先运行 i-want run")
        }
        switch action {
        case "latest":
            print(latest.body)
        case "export":
            let path = arguments.dropFirst().first
                ?? FileManager.default.currentDirectoryPath + "/i-want-report.txt"
            let url = URL(fileURLWithPath: path)
            try Data(latest.body.utf8).write(to: url, options: [.atomic])
            print("已导出：\(url.path)")
        default:
            throw CLIError.usage("未知 report 操作：\(action)")
        }
    }

    private static func market(_ arguments: [String], store: StateStore) async throws {
        guard let action = arguments.first else {
            throw CLIError.usage(
                "用法：i-want market <baseline|listings|search-links|add>"
            )
        }
        let state = try store.load()

        if action == "search-links" {
            let selectedID = arguments.dropFirst().first
            let products = state.products.filter {
                $0.marketplaceEnabled && (selectedID == nil || $0.id == selectedID)
            }
            for product in products {
                for link in MarketplaceBrowserBridge.searchLinks(for: product) {
                    print("\(product.id)\t\(link.variantID)\t\(link.query)\t\(link.url.absoluteString)")
                }
            }
            print("\n\(MarketplaceBrowserBridge.policyNotice)")
            return
        }

        if action == "add" {
            guard let productID = option("--product", in: arguments),
                  let title = option("--title", in: arguments),
                  let priceText = option("--price", in: arguments),
                  let price = Decimal(string: priceText, locale: Locale(identifier: "en_US_POSIX")),
                  let urlText = option("--url", in: arguments),
                  let url = URL(string: urlText),
                  let product = state.products.first(where: { $0.id == productID })
            else {
                throw CLIError.usage(
                    "用法：i-want market add --product <id> --title <标题> --price <元> "
                    + "--url <闲鱼HTTPS链接> [--variant <id>] [--whole-product]"
                )
            }
            let requestedVariant = option("--variant", in: arguments)
            guard let variant = product.variants.first(where: {
                requestedVariant == nil ? $0.priceStatus == .marketplace : $0.id == requestedVariant
            }) else {
                throw CLIError.usage("找不到可用型号：\(requestedVariant ?? "默认")")
            }
            let now = Date()
            let listing = try ManualMarketplaceService.makeListing(
                product: product,
                variantID: variant.id,
                title: title,
                description: option("--description", in: arguments) ?? title,
                priceCNY: price,
                listingURL: url,
                sellerID: option("--seller", in: arguments),
                isWholeProductPrice: arguments.contains("--whole-product"),
                now: now
            )
            let result = try MonitoringEngine(store: store).run(
                productID: product.id,
                now: now,
                additionalBatch: IngestionBatch(listings: [listing])
            )
            print("已导入：\(listing.id)｜¥\(PriceFieldRenderer.integer(price))｜\(title)")
            print("简报：\(result.reportURL.path)")
            if !listing.isWholeProductPrice {
                print("提示：未指定 --whole-product，不会进入价格基线。")
            }
            return
        }

        guard arguments.count >= 2 else {
            throw CLIError.usage("用法：i-want market <baseline|listings> <product-id>")
        }
        let productID = arguments[1]
        switch action {
        case "baseline":
            let baselines = state.priceBaselines
                .filter { $0.productID == productID }
                .sorted(by: { $0.capturedAt > $1.capturedAt })
            guard !baselines.isEmpty else {
                print("尚无有效基线：\(productID)")
                return
            }
            for baseline in baselines {
                let average = baseline.averageListingPriceCNY
                    .map { "¥\(PriceFieldRenderer.integer($0))" } ?? "不计算"
                let median = baseline.medianListingPriceCNY
                    .map { "¥\(PriceFieldRenderer.integer($0))" } ?? "-"
                let p25 = baseline.p25ListingPriceCNY.map(PriceFieldRenderer.integer) ?? "-"
                let p75 = baseline.p75ListingPriceCNY.map(PriceFieldRenderer.integer) ?? "-"
                print(
                    "\(baseline.groupLabel)\tn=\(baseline.validSampleCount)\t"
                    + "均价 \(average)\t中位数 \(median)\tIQR ¥\(p25)～¥\(p75)\t"
                    + baseline.reliability.displayName
                )
            }
        case "listings":
            let listings = state.listings
                .filter { $0.productID == productID }
                .sorted(by: { $0.lastObservedAt > $1.lastObservedAt })
            for listing in listings {
                print(
                    "\(listing.id)\t¥\(PriceFieldRenderer.integer(listing.priceCNY))\t"
                    + "\(listing.status.rawValue)\t\(listing.groupLabel)\t\(listing.title)"
                )
            }
        default:
            throw CLIError.usage("未知 market 操作：\(action)")
        }
    }

    private static func seller(_ arguments: [String], store: StateStore) throws {
        guard let action = arguments.first else {
            throw CLIError.usage("用法：i-want seller <queue|classify>")
        }
        let state = try store.load()
        switch action {
        case "automation":
            try sellerAutomation(Array(arguments.dropFirst()), store: store)
        case "queue":
            let contactedSince = Date().addingTimeInterval(-24 * 60 * 60)
            let contactedCount = state.sellerConversations.filter {
                $0.firstContactAt >= contactedSince
            }.count
            let remaining = max(
                0,
                SellerContactPolicy.maximumInitialContactsPerRollingDay - contactedCount
            )
            let queue = state.listings.compactMap { listing -> (MarketplaceListing, LowPriceAssessment)? in
                guard let baseline = state.priceBaselines
                    .filter({
                        $0.productID == listing.productID
                            && $0.variantID == listing.variantID
                            && $0.groupKey == listing.groupKey
                            && $0.validSampleCount >= 5
                    })
                    .max(by: { $0.capturedAt < $1.capturedAt }),
                      let assessment = MarketplaceStatistics.assess(
                        listingPrice: listing.priceCNY,
                        against: baseline
                      ),
                      state.sellerConversations.contains(where: {
                          $0.listingID == listing.id && $0.classification == .human
                      }) == false
                else { return nil }
                return (listing, assessment)
            }
            .sorted(by: { $0.1.deviation > $1.1.deviation })
            .prefix(remaining)

            if queue.isEmpty {
                print("核验队列为空")
            }
            for (listing, assessment) in queue {
                let percent = NSDecimalNumber(decimal: assessment.deviation * 100).intValue
                print(
                    "\(listing.id)\t¥\(PriceFieldRenderer.integer(listing.priceCNY))\t"
                    + "低\(percent)%\t\(assessment.band.displayName)\t\(listing.title)"
                )
            }
        case "classify":
            let selectedID = arguments.dropFirst().first
            let conversations = state.sellerConversations.filter {
                selectedID == nil || $0.id == selectedID
            }
            for conversation in conversations {
                let result = SellerReplyClassifier.classify(conversation)
                print("\(conversation.id)\t\(result.0.displayName)\t\(result.1)")
            }
        case "question":
            guard arguments.count >= 2,
                  let listing = state.listings.first(where: { $0.id == arguments[1] })
            else {
                throw CLIError.usage("用法：i-want seller question <listing-id>")
            }
            print(SellerContactPolicy.initialQuestion(for: listing))
            print("\n\(MarketplaceBrowserBridge.policyNotice)")
        case "follow-up":
            guard arguments.count >= 2,
                  let listing = state.listings.first(where: { $0.id == arguments[1] }),
                  let existing = state.sellerConversations.first(where: {
                      $0.listingID == listing.id
                  })
            else {
                throw CLIError.usage(
                    "用法：i-want seller follow-up <listing-id> [--record-sent]"
                )
            }
            guard existing.followUpAt == nil else {
                throw ManualMarketplaceError.followUpAlreadyRecorded
            }
            guard SellerContactPolicy.canFollowUp(existing, now: Date()) else {
                throw ManualMarketplaceError.followUpTooSoon
            }
            print(SellerContactPolicy.followUpQuestion(for: listing))
            if arguments.contains("--record-sent") {
                let now = Date()
                let conversation = try ManualMarketplaceService.recordFollowUp(
                    listing: listing,
                    conversation: existing,
                    now: now
                )
                _ = try MonitoringEngine(store: store).run(
                    productID: listing.productID,
                    now: now,
                    additionalBatch: IngestionBatch(
                        listings: [listing],
                        sellerConversations: [conversation]
                    )
                )
                print("\n已记录本次补问；该卖家不会再次进入补问。")
            } else {
                print("\n在闲鱼中实际发送后，加 --record-sent 再运行一次以记录。")
            }
            print("\n\(MarketplaceBrowserBridge.policyNotice)")
        case "record":
            guard arguments.count >= 2,
                  let reply = option("--reply", in: arguments),
                  let listing = state.listings.first(where: { $0.id == arguments[1] })
            else {
                throw CLIError.usage(
                    "用法：i-want seller record <listing-id> --reply <回复> "
                    + "[--confirms-exact] [--confirms-whole-price] "
                    + "[--confirms-status] [--supports-protection]"
                )
            }
            let now = Date()
            let existing = state.sellerConversations.first {
                $0.listingID == listing.id
            }
            let conversation = try ManualMarketplaceService.recordReply(
                listing: listing,
                existingConversation: existing,
                allConversations: state.sellerConversations,
                reply: reply,
                confirmsExactProduct: arguments.contains("--confirms-exact"),
                confirmsWholeProductPrice: arguments.contains("--confirms-whole-price"),
                confirmsKeyStatus: arguments.contains("--confirms-status"),
                supportsPlatformProtection: arguments.contains("--supports-protection"),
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
            guard let saved = result.state.sellerConversations.first(where: {
                $0.id == conversation.id
            }) else {
                throw CLIError.usage("回复记录未保存")
            }
            print(
                "已记录：\(saved.classification.displayName)｜\(saved.classificationReason)"
            )
            if result.report.verifiedOpportunityCount > 0 {
                print("已通过全部门槛并生成核验机会")
            } else {
                print("尚未通过全部机会门槛")
            }
        default:
            throw CLIError.usage("未知 seller 操作：\(action)")
        }
    }

    private static func sellerAutomation(
        _ arguments: [String],
        store: StateStore
    ) throws {
        guard let action = arguments.first else {
            throw CLIError.usage(
                "用法：i-want seller automation "
                    + "<doctor|login|prepare|status|enqueue|run|poll>"
            )
        }
        let service = ConversationAutomationService(stateStore: store)
        switch action {
        case "doctor", "login":
            let mode: ConversationAutomationRunnerMode =
                action == "doctor" ? .doctor : .login
            let event = try ConversationAutomationRunner.execute(
                mode: mode,
                paths: store.paths
            )
            print(event.detail ?? event.outcome.rawValue)
        case "prepare":
            let queue = try service.refresh()
            printAutomationQueue(queue)
        case "status":
            let queue = try ConversationAutomationStore(paths: store.paths).load()
            printAutomationQueue(queue)
        case "enqueue":
            guard arguments.count >= 2 else {
                throw CLIError.usage(
                    "用法：i-want seller automation enqueue <listing-id>"
                )
            }
            let queue = try service.enqueue(listingID: arguments[1])
            printAutomationQueue(queue)
        case "run", "poll":
            guard arguments.count >= 2 else {
                throw CLIError.usage(
                    "用法：i-want seller automation \(action) <task-id>"
                )
            }
            let queue = try service.refresh()
            guard let task = queue.tasks.first(where: { $0.id == arguments[1] }) else {
                throw ConversationAutomationError.taskNotFound
            }
            if action == "poll", task.status != .waitingForReply {
                throw CLIError.usage("只有“已发送，等待回复”的任务可以检查回复")
            }
            print(
                action == "run"
                    ? "浏览器将自动打开会话并填入草稿；请核对后在闲鱼页面点击发送。"
                    : "正在官方闲鱼会话中检查新的可见回复……"
            )
            let event = try ConversationAutomationRunner.execute(
                mode: action == "run" ? .run : .poll,
                task: task,
                paths: store.paths
            )
            let applied = try service.apply(event)
            let updated = applied.queue.tasks.first { $0.id == task.id }
            print(updated?.lastDetail ?? event.outcome.rawValue)
            print("状态：\(updated?.status.displayName ?? event.outcome.rawValue)")
        default:
            throw CLIError.usage("未知 seller automation 操作：\(action)")
        }
    }

    private static func printAutomationQueue(
        _ queue: ConversationAutomationQueue
    ) {
        if queue.tasks.isEmpty {
            print("自动会话队列为空")
            return
        }
        for task in queue.tasks {
            print(
                "\(task.id)\t\(task.kind.displayName)\t"
                    + "\(task.status.displayName)\t\(task.listingID)"
            )
        }
    }

    private static func validateState(_ arguments: [String], store: StateStore) throws {
        guard arguments.first == "validate" else {
            throw CLIError.usage("用法：i-want state validate")
        }
        let issues = StateValidator.validate(try store.load())
        if issues.isEmpty {
            print("状态有效")
            return
        }
        for issue in issues {
            print("[\(issue.severity.rawValue)] \(issue.path)：\(issue.message)")
        }
        if issues.contains(where: { $0.severity == .error }) {
            throw CLIError.validationFailed
        }
    }

    private static func app(_ arguments: [String]) throws {
        guard let action = arguments.first, ["build", "install"].contains(action) else {
            throw CLIError.usage("用法：i-want app <build|install>")
        }
        let root = try findProjectRoot()
        let script = root.appendingPathComponent(
            action == "build" ? "Scripts/build-app.sh" : "Scripts/install-app.sh"
        )
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [script.path]
        process.currentDirectoryURL = root
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CLIError.processFailed(action, process.terminationStatus)
        }
    }

    private static func option(_ name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else {
            return nil
        }
        return arguments[index + 1]
    }

    private static func findProjectRoot() throws -> URL {
        var candidate = URL(
            fileURLWithPath: FileManager.default.currentDirectoryPath,
            isDirectory: true
        )
        while candidate.path != "/" {
            if FileManager.default.fileExists(
                atPath: candidate.appendingPathComponent("Package.swift").path
            ) {
                return candidate
            }
            candidate.deleteLastPathComponent()
        }
        throw CLIError.usage("无法定位 Package.swift，请在项目目录内运行 app 命令")
    }

    private static let usage = """
    I want｜新品与二手行情监控

    watchlist list
    watchlist add --id <id> --name <名称> [--category upcoming|released|discontinued] [--marketplace]
    watchlist disable <id>
    watchlist import <watchlist.json>
    watchlist export [watchlist.json]
    run [--product <id>] [--offline]
    source list
    source check
    credential status
    credential set <account>
    credential remove <account>
    report latest
    report export [path]
    market baseline <product-id>
    market listings <product-id>
    market search-links [product-id]
    market add --product <id> --title <标题> --price <元> --url <闲鱼链接> [--variant <id>] [--whole-product]
    seller queue
    seller classify [conversation-id]
    seller question <listing-id>
    seller follow-up <listing-id> [--record-sent]
    seller record <listing-id> --reply <回复> [核验确认参数]
    seller automation doctor
    seller automation login
    seller automation prepare
    seller automation status
    seller automation enqueue <listing-id>
    seller automation run <task-id>
    seller automation poll <task-id>
    state validate
    app build
    app install

    环境变量 IWANT_DATA_DIR 可覆盖本地数据目录。
    """
}

enum CLIError: LocalizedError {
    case usage(String)
    case validationFailed
    case processFailed(String, Int32)
    case sourceCheckFailed(Int)
    case contactLimitReached

    var errorDescription: String? {
        switch self {
        case let .usage(message): message
        case .validationFailed: "状态校验失败"
        case let .processFailed(name, status): "\(name) 失败，退出码 \(status)"
        case let .sourceCheckFailed(count): "\(count) 个来源连接失败"
        case .contactLimitReached: "过去 24 小时已达到最多 3 个首次联系对象"
        }
    }
}
