import SwiftUI
import IWantCore
import UniformTypeIdentifiers

struct MenuBarPanel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: model.statusSymbol)
                    .font(.title2)
                VStack(alignment: .leading) {
                    Text("I want")
                        .font(.headline)
                    Text(lastUpdateText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            HStack {
                Metric(value: model.latestReport?.updatedProductCount ?? 0, label: "有更新")
                Divider().frame(height: 32)
                Metric(value: model.latestReport?.verifiedOpportunityCount ?? 0, label: "已核验机会")
            }

            if let report = model.latestReport {
                Divider()
                ScrollView {
                    Text(report.body)
                        .font(.caption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 260)
            } else {
                ContentUnavailableView("尚无简报", systemImage: "doc.text")
                    .frame(height: 120)
            }

            if let error = model.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("立即刷新") { model.refresh() }
                    .disabled(model.isRefreshing)
                Button("打开完整简报") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("设置") { openSettings() }
                Button("退出") { NSApp.terminate(nil) }
            }
        }
        .padding()
    }

    private var lastUpdateText: String {
        guard let date = model.state.lastSuccessfulRunAt else { return "尚未成功更新" }
        return "上次成功更新 \(date.formatted(date: .abbreviated, time: .shortened))"
    }
}

private struct Metric: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(alignment: .leading) {
            Text("\(value)")
                .font(.title2.bold())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MainWindow: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAddProduct = false
    @State private var editingProduct: TrackedProduct?
    @State private var productPendingDeletion: TrackedProduct?

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selectedProductID) {
                Section("筛选") {
                    Button("全部") { model.categoryFilter = nil }
                    ForEach(ProductCategory.allCases, id: \.self) { category in
                        Button(category.displayName) { model.categoryFilter = category }
                    }
                }
                Section("产品") {
                    ForEach(model.displayedProducts) { product in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(product.name)
                                Text(PriceFieldRenderer.render(
                                    product: product,
                                    baselines: model.state.priceBaselines
                                ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !product.enabled {
                                Text("已暂停")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(product.id)
                        .opacity(product.enabled ? 1 : 0.68)
                        .contextMenu {
                            Button("编辑") {
                                editingProduct = product
                            }
                            Button("删除", role: .destructive) {
                                productPendingDeletion = product
                            }
                        }
                    }
                }
            }
            .navigationTitle("追踪产品")
        } detail: {
            if let id = model.selectedProductID,
               let product = model.state.products.first(where: { $0.id == id }) {
                ProductDetail(product: product)
                    .environmentObject(model)
            } else if let report = model.latestReport {
                ScrollView {
                    Text(report.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("最新简报")
            } else {
                ContentUnavailableView("选择产品", systemImage: "binoculars")
            }
        }
        .toolbar {
            Button {
                showingAddProduct = true
            } label: {
                Label("添加商品", systemImage: "plus")
            }
            Button {
                editingProduct = selectedProduct
            } label: {
                Label("编辑商品", systemImage: "pencil")
            }
            .disabled(selectedProduct == nil)
            Button {
                model.refresh()
            } label: {
                Label("立即刷新", systemImage: "arrow.clockwise")
            }
            .disabled(model.isRefreshing)
        }
        .sheet(isPresented: $showingAddProduct) {
            ProductEditorSheet(
                product: nil,
                catalog: model.productLocatorCatalog,
                trackedProductIDs: Set(model.state.products.map(\.id))
            )
            .environmentObject(model)
        }
        .sheet(item: $editingProduct) { product in
            ProductEditorSheet(
                product: product,
                catalog: model.productLocatorCatalog,
                trackedProductIDs: Set(model.state.products.map(\.id))
            )
            .environmentObject(model)
        }
        .alert(
            "删除追踪商品？",
            isPresented: Binding(
                get: { productPendingDeletion != nil },
                set: { if !$0 { productPendingDeletion = nil } }
            )
        ) {
            Button("取消", role: .cancel) {
                productPendingDeletion = nil
            }
            Button("删除", role: .destructive) {
                if let id = productPendingDeletion?.id {
                    _ = model.deleteProduct(id: id)
                }
                productPendingDeletion = nil
            }
        } message: {
            if let product = productPendingDeletion {
                Text("“\(product.name)”及其本地行情、价格样本和卖家记录会一并删除；历史简报保持不变。")
            }
        }
    }

    private var selectedProduct: TrackedProduct? {
        guard let id = model.selectedProductID else { return nil }
        return model.state.products.first { $0.id == id }
    }
}

private struct ProductDetail: View {
    @EnvironmentObject private var model: AppModel
    let product: TrackedProduct
    @State private var showingListingImporter = false
    @State private var listingForReply: MarketplaceListing?
    @State private var copiedListingID: String?
    @State private var copiedFollowUpListingID: String?

    var body: some View {
        List {
            Section {
                LabeledContent(
                    "价格",
                    value: PriceFieldRenderer.render(
                        product: product,
                        baselines: model.state.priceBaselines
                    )
                )
                LabeledContent("状态", value: statusText)
                LabeledContent("分类", value: product.category.displayName)
                LabeledContent("监控", value: product.enabled ? "已启用" : "已暂停")
            }

            Section("匹配信息") {
                LabeledContent(
                    "别名",
                    value: product.aliases.isEmpty
                        ? "无"
                        : product.aliases.map(\.value).joined(separator: "、")
                )
                LabeledContent(
                    "型号",
                    value: product.variants.map(\.name).joined(separator: "、")
                )
            }

            if !product.separationRules.isEmpty {
                Section("防混淆规则") {
                    ForEach(product.separationRules, id: \.self) { Text($0) }
                }
            }

            Section("最近信息与来源") {
                let updates = model.state.updates
                    .filter { $0.productID == product.id }
                    .sorted(by: { $0.lastObservedAt > $1.lastObservedAt })
                if updates.isEmpty {
                    Text("无新信息")
                }
                ForEach(updates) { update in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(update.fact).font(.headline)
                        Text(update.impact).foregroundStyle(.secondary)
                        ForEach(update.evidence) { evidence in
                            Link(
                                "\(evidence.grade.rawValue)级 · \(evidence.publisher) · \(evidence.originalPublishedAt.formatted(date: .abbreviated, time: .omitted))",
                                destination: evidence.sourceURL
                            )
                        }
                    }
                }
            }

            Section("14日价格样本") {
                let baselines = model.state.priceBaselines.filter { $0.productID == product.id }
                if baselines.isEmpty {
                    Text(product.marketplaceEnabled ? "二手价未核验" : "未启用二手监控")
                }
                ForEach(baselines) { baseline in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(baseline.groupLabel).font(.headline)
                        Text("n=\(baseline.validSampleCount) · \(baseline.reliability.displayName)")
                        if let median = baseline.medianListingPriceCNY {
                            Text("中位数 ¥\(PriceFieldRenderer.integer(median))")
                        }
                    }
                }
            }

            if product.marketplaceEnabled {
                Section("闲鱼会话自动化") {
                    Text(
                        "助手只操作 goofish.com 官方网页：自动打开会话、填入核验问题并检查可见回复。登录、验证码和最终发送由你本人确认。"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    HStack {
                        Button("登录/检测闲鱼") {
                            model.openXianyuAutomationLogin()
                        }
                        .disabled(model.activeConversationAutomationTaskID != nil)
                        if model.activeConversationAutomationTaskID == "xianyu-login" {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Spacer()
                        Text(
                            "\(model.conversationAutomationQueue.tasks.filter { $0.productID == product.id && !$0.status.isTerminal }.count) 个待处理"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    if let notice = model.conversationAutomationNotice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("闲鱼人工核验") {
                    ForEach(MarketplaceBrowserBridge.searchLinks(for: product)) { link in
                        Link(
                            "在闲鱼搜索：\(link.title)",
                            destination: link.url
                        )
                    }
                    Button("手动导入闲鱼挂牌") {
                        showingListingImporter = true
                    }
                    Text(MarketplaceBrowserBridge.policyNotice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("已导入挂牌") {
                    let listings = model.state.listings
                        .filter { $0.productID == product.id }
                        .sorted { $0.lastObservedAt > $1.lastObservedAt }
                    if listings.isEmpty {
                        Text("尚未导入挂牌")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(listings.prefix(20)) { listing in
                        VStack(alignment: .leading, spacing: 6) {
                            Link(
                                "\(listing.title) · ¥\(PriceFieldRenderer.integer(listing.priceCNY))",
                                destination: listing.listingURL
                            )
                            Text(listing.groupLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack {
                                Button(
                                    copiedListingID == listing.id
                                        ? "已复制核验问题" : "复制核验问题"
                                ) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(
                                        SellerContactPolicy.initialQuestion(for: listing),
                                        forType: .string
                                    )
                                    copiedListingID = listing.id
                                }
                                Button("记录卖家回复") {
                                    listingForReply = listing
                                }
                            }
                            if let task = model.conversationAutomationQueue.tasks.first(
                                where: {
                                    $0.listingID == listing.id && !$0.status.isTerminal
                                }
                            ) {
                                HStack {
                                    Label(
                                        task.status.displayName,
                                        systemImage: automationSystemImage(task.status)
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    Spacer()
                                    if model.activeConversationAutomationTaskID == task.id {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else if task.status == .waitingForReply {
                                        Button("立即检查回复") {
                                            model.runConversationAutomation(
                                                taskID: task.id,
                                                mode: .poll
                                            )
                                        }
                                    } else {
                                        Button(
                                            task.status == .awaitingSendConfirmation
                                                ? "重新打开草稿" : "自动打开并填入"
                                        ) {
                                            model.runConversationAutomation(
                                                taskID: task.id,
                                                mode: .run
                                            )
                                        }
                                    }
                                }
                            } else if !model.state.sellerConversations.contains(
                                where: { $0.listingID == listing.id }
                            ) {
                                Button("加入自动会话队列") {
                                    model.enqueueConversationAutomation(
                                        listingID: listing.id
                                    )
                                }
                            }
                            if let conversation = model.state.sellerConversations.first(
                                where: { $0.listingID == listing.id }
                            ) {
                                Label(
                                    "\(conversation.classification.displayName)：\(conversation.classificationReason)",
                                    systemImage: conversation.classification == .human
                                        ? "person.crop.circle.badge.checkmark"
                                        : "bubble.left"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                if let followedAt = conversation.followUpAt {
                                    Label(
                                        "已于 \(followedAt.formatted(date: .abbreviated, time: .shortened)) 补问，不再重复",
                                        systemImage: "checkmark.bubble"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                } else if SellerContactPolicy.canFollowUp(
                                    conversation,
                                    now: Date()
                                ) {
                                    HStack {
                                        Button(
                                            copiedFollowUpListingID == listing.id
                                                ? "已复制补问" : "复制唯一一次补问"
                                        ) {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(
                                                SellerContactPolicy.followUpQuestion(
                                                    for: listing
                                                ),
                                                forType: .string
                                            )
                                            copiedFollowUpListingID = listing.id
                                        }
                                        Button("记录已在闲鱼发送") {
                                            _ = model.recordSellerFollowUp(
                                                listingID: listing.id
                                            )
                                        }
                                    }
                                } else {
                                    Text(
                                        "可在 \(conversation.firstContactAt.addingTimeInterval(SellerContactPolicy.minimumFollowUpInterval).formatted(date: .abbreviated, time: .shortened)) 后补问一次"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            if let error = model.lastError {
                Section("错误") {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(product.name)
        .sheet(isPresented: $showingListingImporter) {
            ManualListingSheet(product: product)
                .environmentObject(model)
        }
        .sheet(item: $listingForReply) { listing in
            SellerReplySheet(listing: listing)
                .environmentObject(model)
        }
    }

    private var statusText: String {
        if !product.enabled {
            return "已暂停"
        }
        if model.state.verifiedOpportunities.contains(where: { $0.productID == product.id }) {
            return "已核验机会"
        }
        if model.state.riskAlerts.contains(where: { $0.productID == product.id && $0.resolvedAt == nil }) {
            return "风险警报"
        }
        if model.state.sellerConversations.contains(where: { conversation in
            model.state.listings.first(where: {
                $0.id == conversation.listingID
            })?.productID == product.id
        }) {
            return "待人工核验"
        }
        return model.state.updates.contains(where: { $0.productID == product.id })
            ? "有更新" : "无新信息"
    }

    private func automationSystemImage(
        _ status: ConversationAutomationStatus
    ) -> String {
        switch status {
        case .draftReady: "text.bubble"
        case .loginRequired: "person.badge.key"
        case .awaitingSendConfirmation: "paperplane"
        case .waitingForReply: "clock.badge"
        case .replyCaptured: "tray.and.arrow.down"
        case .completed: "checkmark.circle"
        case .blocked: "exclamationmark.triangle"
        }
    }
}

private struct ManualListingSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let product: TrackedProduct

    @State private var variantID: String
    @State private var title = ""
    @State private var description = ""
    @State private var priceText = ""
    @State private var urlText = ""
    @State private var sellerID = ""
    @State private var isWholeProductPrice = false
    @State private var localError: String?

    init(product: TrackedProduct) {
        self.product = product
        _variantID = State(
            initialValue: product.variants.first(where: {
                $0.priceStatus == .marketplace
            })?.id ?? ""
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("导入闲鱼挂牌")
                    .font(.title2.bold())
                Spacer()
                Button("取消") { dismiss() }
                Button("导入") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            Form {
                Section("商品") {
                    LabeledContent("追踪产品", value: product.name)
                    Picker("型号", selection: $variantID) {
                        ForEach(
                            product.variants.filter {
                                $0.priceStatus == .marketplace
                            }
                        ) { variant in
                            Text(variant.name).tag(variant.id)
                        }
                    }
                    TextField("闲鱼商品标题", text: $title)
                    TextField("挂牌价（元）", text: $priceText)
                    TextField("闲鱼 HTTPS 商品链接", text: $urlText)
                    TextField("商品描述（可选）", text: $description, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("卖家标识（可选，不填则匿名）", text: $sellerID)
                    Toggle("页面价格明确是整机/完整商品价格", isOn: $isWholeProductPrice)
                }
                Section("边界") {
                    Text("这里只记录你在闲鱼官方页面看到的挂牌，不会自动抓取、登录、联系卖家或下单。未确认整机价格的记录不会进入价格基线。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let localError {
                    Section {
                        Label(localError, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 560, height: 600)
    }

    private func save() {
        if model.importManualListing(
            productID: product.id,
            variantID: variantID,
            title: title,
            description: description,
            priceText: priceText,
            urlText: urlText,
            sellerID: sellerID,
            isWholeProductPrice: isWholeProductPrice
        ) {
            dismiss()
        } else {
            localError = model.lastError ?? "导入失败"
        }
    }
}

private struct SellerReplySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let listing: MarketplaceListing

    @State private var reply = ""
    @State private var confirmsExactProduct = false
    @State private var confirmsWholeProductPrice = false
    @State private var confirmsKeyStatus = false
    @State private var supportsPlatformProtection = false
    @State private var localError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("记录卖家回复")
                    .font(.title2.bold())
                Spacer()
                Button("取消") { dismiss() }
                Button("保存并核验") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            Form {
                Section("建议在闲鱼中发送的问题") {
                    Text(SellerContactPolicy.initialQuestion(for: listing))
                        .textSelection(.enabled)
                    Button("复制问题") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            SellerContactPolicy.initialQuestion(for: listing),
                            forType: .string
                        )
                    }
                }
                Section("人工记录") {
                    TextField("粘贴卖家的实际回复", text: $reply, axis: .vertical)
                        .lineLimit(4...8)
                    Toggle("回复确认准确型号/配置", isOn: $confirmsExactProduct)
                    Toggle("回复确认页面价为整机价格", isOn: $confirmsWholeProductPrice)
                    Toggle("回复确认激活、维修等关键状态", isOn: $confirmsKeyStatus)
                    Toggle("支持闲鱼担保、验货宝或当面测试", isOn: $supportsPlatformProtection)
                }
                Section {
                    Text("只有回复被判定为人工回复、四项门槛全部确认，且已有至少 5 个同组有效挂牌样本时，才会生成“已核验机会”。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let localError {
                    Section {
                        Label(localError, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 620, height: 680)
    }

    private func save() {
        if model.recordSellerReply(
            listingID: listing.id,
            reply: reply,
            confirmsExactProduct: confirmsExactProduct,
            confirmsWholeProductPrice: confirmsWholeProductPrice,
            confirmsKeyStatus: confirmsKeyStatus,
            supportsPlatformProtection: supportsPlatformProtection
        ) {
            dismiss()
        } else {
            localError = model.lastError ?? "保存失败"
        }
    }
}

private struct ProductEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private let catalog: [TrackedProduct]
    private let trackedProductIDs: Set<String>
    private let initiallyEditing: Bool

    @State private var descriptionText = ""
    @State private var targetProductID: String?
    @State private var preferredID: String?
    @State private var name: String
    @State private var category: ProductCategory
    @State private var enabled: Bool
    @State private var marketplaceEnabled: Bool
    @State private var aliasesText: String
    @State private var variantsText: String
    @State private var separationRulesText: String
    @State private var localError: String?

    init(
        product: TrackedProduct?,
        catalog: [TrackedProduct],
        trackedProductIDs: Set<String>
    ) {
        self.catalog = catalog
        self.trackedProductIDs = trackedProductIDs
        self.initiallyEditing = product != nil
        let input = product.map(TrackedProductInput.init(product:))
            ?? TrackedProductInput(name: "")
        _targetProductID = State(initialValue: product?.id)
        _preferredID = State(initialValue: product?.id)
        _name = State(initialValue: input.name)
        _category = State(initialValue: input.category)
        _enabled = State(initialValue: input.enabled)
        _marketplaceEnabled = State(initialValue: input.marketplaceEnabled)
        _aliasesText = State(initialValue: input.aliases.joined(separator: "\n"))
        _variantsText = State(initialValue: input.variants.joined(separator: "\n"))
        _separationRulesText = State(
            initialValue: input.separationRules.joined(separator: "\n")
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(sheetTitle)
                    .font(.title2.bold())
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()

            Divider()

            Form {
                if !initiallyEditing {
                    Section("模糊定位") {
                        TextField(
                            "描述个大概，例如：苹果那台圆筒形的老 Mac Pro，12 核双 D700",
                            text: $descriptionText,
                            axis: .vertical
                        )
                        .lineLimit(2...4)

                        if !descriptionText.trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ).isEmpty {
                            if matches.isEmpty {
                                Label(
                                    "当前产品库没有可靠匹配，可按描述创建后再修正名称。",
                                    systemImage: "questionmark.circle"
                                )
                                .foregroundStyle(.secondary)
                            } else {
                                ForEach(matches) { match in
                                    Button {
                                        apply(match.product)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "scope")
                                                .foregroundStyle(.tint)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(match.product.name)
                                                    .foregroundStyle(.primary)
                                                Text(
                                                    "\(confidenceText(match.confidence))匹配 · "
                                                    + match.matchReason
                                                    + (trackedProductIDs.contains(match.product.id)
                                                        ? " · 已在追踪列表" : "")
                                                )
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .foregroundStyle(.tertiary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Button {
                                applyDescriptionAsNewProduct()
                            } label: {
                                Label("按这段描述创建新商品", systemImage: "plus.circle")
                            }
                        }
                    }
                }

                if !initiallyEditing, let targetProductID {
                    Section {
                        HStack {
                            Label(
                                "已定位到追踪列表中的商品，保存将更新它。",
                                systemImage: "checkmark.circle.fill"
                            )
                            .foregroundStyle(.green)
                            Spacer()
                            Button("改为新增") {
                                self.targetProductID = nil
                                preferredID = nil
                            }
                        }
                        Text("稳定 ID：\(targetProductID)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("基本信息") {
                    TextField("商品名称", text: $name)
                    Picker("分类", selection: $category) {
                        ForEach(ProductCategory.allCases, id: \.self) { category in
                            Text(category.displayName).tag(category)
                        }
                    }
                    Toggle("启用监控", isOn: $enabled)
                    Toggle("监控二手行情", isOn: $marketplaceEnabled)
                }

                Section("匹配与型号") {
                    TextField(
                        "别名（每行一个）",
                        text: $aliasesText,
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                    TextField(
                        "独立型号（每行一个）",
                        text: $variantsText,
                        axis: .vertical
                    )
                    .lineLimit(2...6)
                    Text("别名和型号会参与模糊定位；不同价格配置应拆成独立型号。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("防混淆规则") {
                    TextField(
                        "每行一条，例如：不得与第一代混算",
                        text: $separationRulesText,
                        axis: .vertical
                    )
                    .lineLimit(2...6)
                }

                if let error = localError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 640, height: 720)
    }

    private var sheetTitle: String {
        targetProductID == nil ? "添加追踪商品" : "编辑追踪商品"
    }

    private var matches: [ProductLocation] {
        ProductLocator.locate(descriptionText, in: catalog, limit: 4)
    }

    private func apply(_ product: TrackedProduct) {
        let input = TrackedProductInput(product: product)
        targetProductID = trackedProductIDs.contains(product.id) ? product.id : nil
        preferredID = product.id
        name = input.name
        category = input.category
        enabled = true
        marketplaceEnabled = input.marketplaceEnabled
        aliasesText = input.aliases.joined(separator: "\n")
        variantsText = input.variants.joined(separator: "\n")
        separationRulesText = input.separationRules.joined(separator: "\n")
        localError = nil
    }

    private func applyDescriptionAsNewProduct() {
        let input = ProductLocator.inferredInput(from: descriptionText)
        targetProductID = nil
        preferredID = nil
        name = input.name
        category = input.category
        enabled = input.enabled
        marketplaceEnabled = input.marketplaceEnabled
        aliasesText = input.aliases.joined(separator: "\n")
        variantsText = input.variants.joined(separator: "\n")
        separationRulesText = input.separationRules.joined(separator: "\n")
        localError = nil
    }

    private func save() {
        let input = TrackedProductInput(
            name: name,
            category: category,
            enabled: enabled,
            marketplaceEnabled: marketplaceEnabled,
            aliases: splitLines(aliasesText),
            variants: splitLines(variantsText),
            separationRules: splitLines(separationRulesText)
        )
        if model.saveProduct(
            originalID: targetProductID,
            input: input,
            preferredID: preferredID
        ) != nil {
            dismiss()
        } else {
            localError = model.lastError ?? "保存失败"
        }
    }

    private func splitLines(_ value: String) -> [String] {
        value.components(
            separatedBy: CharacterSet.newlines.union(
                CharacterSet(charactersIn: ",，")
            )
        )
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    }

    private func confidenceText(_ confidence: Double) -> String {
        if confidence >= 0.8 { return "高" }
        if confidence >= 0.5 { return "中" }
        return "可能"
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingImporter = false
    @State private var showingExporter = false
    @State private var redditClientID = ""
    @State private var redditClientSecret = ""
    @State private var redditRefreshToken = ""

    var body: some View {
        Form {
            Section("每天运行") {
                Stepper(
                    "北京时间 \(model.state.settings.scheduleHour.formatted(.number.precision(.integerLength(2)))):"
                    + "\(model.state.settings.scheduleMinute.formatted(.number.precision(.integerLength(2))))",
                    value: $model.state.settings.scheduleHour,
                    in: 0...23
                )
                Stepper(
                    "分钟 \(model.state.settings.scheduleMinute.formatted(.number.precision(.integerLength(2))))",
                    value: $model.state.settings.scheduleMinute,
                    in: 0...55,
                    step: 5
                )
                Picker("通知", selection: $model.state.settings.notificationLevel) {
                    Text("仅重要").tag(NotificationLevel.importantOnly)
                    Text("全部合格事件").tag(NotificationLevel.allQualifying)
                    Text("关闭").tag(NotificationLevel.off)
                }
            }
            Section("产品") {
                ForEach($model.state.products) { $product in
                    Toggle(product.name, isOn: $product.enabled)
                }
            }
            Section("联网来源") {
                ForEach(
                    BuiltInSourceModules.live.map { ($0.id, $0.displayName) },
                    id: \.0
                ) { source in
                    Toggle(
                        source.1,
                        isOn: Binding(
                            get: {
                                !model.state.settings.suspendedSourceModules
                                    .contains(source.0)
                            },
                            set: { enabled in
                                if enabled {
                                    model.state.settings.suspendedSourceModules
                                        .removeAll { $0 == source.0 }
                                } else if !model.state.settings.suspendedSourceModules
                                    .contains(source.0) {
                                    model.state.settings.suspendedSourceModules.append(source.0)
                                }
                            }
                        )
                    )
                }
                if model.state.sourceFailures.isEmpty {
                    Label("当前没有来源故障", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.state.sourceFailures) { failure in
                        Label(
                            failure.message,
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)
                    }
                }
                Text("小米商城与山姆 App 暂无本项目可用的官方授权接口，继续保留人工入口，不调用隐藏接口。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("立即检查来源并刷新简报") {
                    model.refresh()
                }
                .disabled(model.isRefreshing)
            }
            Section("Reddit Data API（可选）") {
                let ready = Set(RedditOAuthCredentials.requiredAccounts)
                    .isSubset(of: model.configuredCredentialAccounts)
                Label(
                    ready ? "已配置获批 OAuth 凭据" : "尚未配置，不会请求 Reddit",
                    systemImage: ready ? "checkmark.shield" : "lock"
                )
                TextField("Client ID", text: $redditClientID)
                    .textContentType(.username)
                SecureField("Client Secret", text: $redditClientSecret)
                SecureField("Refresh Token", text: $redditRefreshToken)
                HStack {
                    Button("保存到 Keychain") {
                        model.saveRedditCredentials(
                            clientID: redditClientID,
                            clientSecret: redditClientSecret,
                            refreshToken: redditRefreshToken
                        )
                        if model.lastError == nil {
                            redditClientID = ""
                            redditClientSecret = ""
                            redditRefreshToken = ""
                        }
                    }
                    Button("移除凭据", role: .destructive) {
                        model.removeRedditCredentials()
                    }
                    .disabled(!ready)
                }
                Link(
                    "查看 Reddit Data API 官方申请说明",
                    destination: URL(
                        string: "https://support.reddithelp.com/hc/en-us/articles/14945211791892-Reddit-Data-API-Wiki"
                    )!
                )
                Text("只接受 Reddit 批准后签发的 OAuth 信息；凭据仅存于本机 Keychain，配置导出和日志均不包含这些值。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("数据") {
                TextField(
                    "本地数据目录（留空使用默认目录）",
                    text: Binding(
                        get: { model.state.settings.localDataDirectory ?? "" },
                        set: { model.state.settings.localDataDirectory = $0.isEmpty ? nil : $0 }
                    )
                )
                HStack {
                    Button("导入 JSON") { showingImporter = true }
                    Button("导出 JSON") { showingExporter = true }
                }
                Text("导出的配置只含追踪产品与设置，不含卖家消息或账号信息。更改数据目录后重启应用生效。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("隐私") {
                Text("账号和会话信息只允许保存在 macOS Keychain。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("清除本地登录状态和缓存", role: .destructive) {
                    model.clearLoginStateAndCache()
                }
            }
            HStack {
                Spacer()
                Button("保存") { model.saveSettings() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                model.importConfiguration(from: url)
            }
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: WatchlistDocument(state: model.state),
            contentType: .json,
            defaultFilename: "i-want-watchlist"
        ) { result in
            if case let .failure(error) = result {
                model.lastError = error.localizedDescription
            }
        }
    }
}

private struct WatchlistDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let state: MonitoringState

    init(state: MonitoringState) {
        self.state = state
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("watchlist-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try ConfigurationIO.export(state: state, to: temporary)
        return FileWrapper(regularFileWithContents: try Data(contentsOf: temporary))
    }
}
