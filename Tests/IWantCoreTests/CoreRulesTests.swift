import Foundation
import Testing
@testable import IWantCore

private let now = Date(timeIntervalSince1970: 1_775_001_600)

@Test
func testDefaultCatalogHasElevenProducts() {
    let products = DefaultCatalog.products
    #expect(products.count == 11)
    #expect(Set(products.map(\.id)).count == 11)
    #expect(products.first(where: { $0.id == "vala-kcar" })?
        .separationRules.contains(where: { $0.contains("VALA Home") }) == true)
    #expect(products.first(where: { $0.id == "huawei-trifold" })?.variants.count == 3)
}

@Test
func testFuzzyProductLocatorUnderstandsApproximateDescriptions() {
    let macMatches = ProductLocator.locate(
        "帮我找苹果那台圆筒形的老电脑，12 核双 D700",
        in: DefaultCatalog.products
    )
    #expect(macMatches.first?.product.id == "mac-pro-2013")
    #expect((macMatches.first?.confidence ?? 0) >= 0.5)

    let chargerMatches = ProductLocator.locate(
        "谷歌第二代无线充电底座",
        in: DefaultCatalog.products
    )
    #expect(chargerMatches.first?.product.id == "pixel-stand-2")
}

@Test
func testFuzzyProductLocatorHonorsConfusingAliases() {
    let matches = ProductLocator.locate(
        "小米昆仑",
        in: DefaultCatalog.products
    )
    #expect(!matches.contains(where: { $0.product.id == "xiaomi-skynomad" }))
}

@Test
func testWatchlistEditorAddsUpdatesAndDeletesProduct() throws {
    var state = DefaultCatalog.makeState()
    let created = try WatchlistEditor.add(
        TrackedProductInput(
            name: "Sony 新款头戴耳机",
            category: .released,
            marketplaceEnabled: true,
            aliases: ["索尼头戴耳机"],
            variants: ["标准版"]
        ),
        to: &state,
        now: now
    )
    #expect(state.products.contains(where: { $0.id == created.id }))
    #expect(created.firstBaselinePending)

    let updated = try WatchlistEditor.update(
        productID: created.id,
        with: TrackedProductInput(
            name: "Sony 新款降噪头戴耳机",
            category: .released,
            enabled: false,
            marketplaceEnabled: true,
            aliases: ["索尼头戴耳机", "Sony ANC"],
            variants: ["标准版", "限定版"],
            separationRules: ["与上一代分开统计"]
        ),
        in: &state,
        now: now.addingTimeInterval(60)
    )
    #expect(updated.id == created.id)
    #expect(!updated.enabled)
    #expect(updated.aliases.count == 2)
    #expect(updated.variants.count == 2)

    try WatchlistEditor.delete(productID: created.id, from: &state)
    #expect(!state.products.contains(where: { $0.id == created.id }))
}

@Test
func testDeletingProductCleansRelatedState() throws {
    var state = DefaultCatalog.makeState()
    state.listings = [listing(id: "candidate", price: 800)]
    state.sellerConversations = [
        sellerConversation(response: "人工回复", readAt: now)
    ]
    state.productInformationBaseline["mac-pro-2013|update"] = "fingerprint"
    state.communityBaseline["mac-pro-2013|post"] = "fingerprint"
    state.marketplaceBaseline["mac-pro-2013|listing"] = "fingerprint"

    try WatchlistEditor.delete(productID: "mac-pro-2013", from: &state)

    #expect(state.listings.isEmpty)
    #expect(state.sellerConversations.isEmpty)
    #expect(!state.priceBaselines.contains(where: { $0.productID == "mac-pro-2013" }))
    #expect(!state.productInformationBaseline.keys.contains(where: {
        $0.hasPrefix("mac-pro-2013|")
    }))
    #expect(!StateValidator.validate(state).contains(where: { $0.severity == .error }))
}

@Test
func testNoUpdateReportIsStrict() {
    let state = DefaultCatalog.makeState()
    let report = ReportGenerator.make(
        state: state,
        updatesThisRun: [],
        marketSummaries: [:],
        opportunitiesThisRun: [],
        now: now
    )

    #expect(report.productLines.count == 11)
    for line in report.productLines {
        #expect(line.text.hasSuffix("｜无新信息"))
        #expect(!line.text.hasSuffix("。"))
        #expect(line.text.split(separator: "｜").count >= 3)
    }
    #expect(report.body.contains("二手中位价¥4050（n=5）"))
    #expect(report.body.hasSuffix("今日结论｜无合格机会"))
}

@Test
func testFiveSampleStatistics() {
    let prices = [2999, 3980, 4050, 4200, 4401]
    let listings = prices.enumerated().map {
        listing(id: "listing-\($0.offset)", price: Decimal($0.element))
    }
    let baseline = MarketplaceStatistics.baselines(listings: listings, now: now).first

    #expect(baseline?.validSampleCount == 5)
    #expect(baseline?.averageListingPriceCNY == Decimal(3926))
    #expect(baseline?.medianListingPriceCNY == Decimal(4050))
    #expect(baseline?.p25ListingPriceCNY == Decimal(3980))
    #expect(baseline?.p75ListingPriceCNY == Decimal(4200))
    #expect(baseline?.reliability == .limited)
}

@Test
func testInsufficientSamplesHaveNoAverage() {
    let listings = [3000, 3200, 3400, 3600].enumerated().map {
        listing(id: "small-\($0.offset)", price: Decimal($0.element))
    }
    let baseline = MarketplaceStatistics.baselines(listings: listings, now: now).first
    #expect(baseline?.validSampleCount == 4)
    #expect(baseline?.averageListingPriceCNY == nil)
    #expect(baseline?.reliability == .insufficient)
}

@Test
func testLowPriceBands() {
    let arguments: [(Decimal, LowPriceBand)] = [
        (Decimal(950), LowPriceBand.slightlyBelow),
        (Decimal(850), LowPriceBand.worthWatching),
        (Decimal(700), LowPriceBand.potentialOpportunity),
        (Decimal(600), LowPriceBand.anomalouslyLow)
    ]
    for (price, expected) in arguments {
        let assessment = MarketplaceStatistics.assess(
            listingPrice: price,
            against: baseline(average: 1000)
        )
        #expect(assessment?.band == expected)
    }
}

@Test
func testAutomaticReplyClassification() {
    let conversation = sellerConversation(
        response: "亲，商品还在的，喜欢可以直接拍",
        readAt: nil
    )
    let result = SellerReplyClassifier.classify(conversation)
    #expect(result.0 == .automatic)
}

@Test
func testHumanReplyClassification() {
    let conversation = sellerConversation(
        response: "型号是12核双D700，页面2999元是整机价格，支持验货宝。",
        readAt: now
    )
    let result = SellerReplyClassifier.classify(conversation)
    #expect(result.0 == .human)
}

@Test
func testOpportunityRequiresHumanReply() {
    var conversation = sellerConversation(
        response: "亲，商品还在的",
        readAt: nil
    )
    conversation.classification = .automatic
    let result = OpportunityEvaluator.evaluate(
        listing: listing(id: "candidate", price: 800),
        baseline: baseline(average: 1000),
        conversation: conversation,
        wasFirstObservedThisRun: true,
        now: now
    )
    #expect(result == nil)
}

@Test
func testVerifiedOpportunityPassesAllGates() {
    var conversation = sellerConversation(
        response: "型号是12核双D700，页面800元是整机价格，支持验货宝。",
        readAt: now
    )
    conversation.classification = .human
    conversation.confirmsExactProduct = true
    conversation.confirmsWholeProductPrice = true
    conversation.confirmsKeyStatus = true
    conversation.supportsPlatformProtection = true
    let result = OpportunityEvaluator.evaluate(
        listing: listing(id: "candidate", price: 800),
        baseline: baseline(average: 1000),
        conversation: conversation,
        wasFirstObservedThisRun: true,
        now: now
    )
    #expect(result != nil)
    #expect(result?.risk == .inspectionRequired)
}

@Test
func testSearchSnippetIsRejected() {
    let update = productUpdate(id: "snippet", kind: .searchSnippet)
    #expect(!EvidencePolicy.isUsable(update))
}

@Test
func testListingCleaningExcludesNoise() {
    var wanted = listing(id: "wanted", price: 3000)
    wanted.title = "高价求购 Mac Pro"
    #expect(ListingCleaner.normalize(wanted).isExcludedCategory)

    let oneYuan = listing(id: "one-yuan", price: 1)
    #expect(ListingCleaner.normalize(oneYuan).isExcludedCategory)
}

@Test
func testIncrementalRunsDeduplicateContent() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("IWantTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = StateStore(paths: DataPaths(root: directory))
    try store.prepareDirectories()

    let firstBatch = IngestionBatch(updates: [productUpdate(id: "first")])
    try write(batch: firstBatch, to: store.paths.inboxDirectory.appendingPathComponent("first.json"))

    let engine = MonitoringEngine(store: store)
    let first = try engine.run(now: now)
    #expect(first.report.updatedProductCount == 1)

    let second = try engine.run(now: now.addingTimeInterval(60))
    #expect(second.report.updatedProductCount == 0)

    let repost = IngestionBatch(updates: [productUpdate(id: "new-id-same-content")])
    try write(batch: repost, to: store.paths.inboxDirectory.appendingPathComponent("repost.json"))
    let third = try engine.run(now: now.addingTimeInterval(120))
    #expect(third.report.updatedProductCount == 0)
}

@Test
func testNewMarketplaceProductCreatesInitialBaseline() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("IWantTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = StateStore(paths: DataPaths(root: directory))
    var state = DefaultCatalog.makeState()
    state.products.append(TrackedProduct(
        id: "new-used-product",
        name: "新增二手产品",
        category: .released,
        marketplaceEnabled: true,
        variants: [
            ProductVariant(
                id: "default",
                name: "默认型号",
                priceStatus: .marketplace,
                primaryMarketplaceGroupKey: "new-group"
            )
        ],
        firstBaselinePending: true
    ))
    try store.save(state)
    let listings = [100, 110, 120, 130, 140].enumerated().map {
        listing(
            id: "new-\($0.offset)",
            price: Decimal($0.element),
            productID: "new-used-product",
            variantID: "default",
            groupKey: "new-group",
            groupLabel: "准确配置完整套装"
        )
    }
    try write(
        batch: IngestionBatch(listings: listings),
        to: store.paths.inboxDirectory.appendingPathComponent("listings.json")
    )

    let result = try MonitoringEngine(store: store).run(now: now)
    let product = result.state.products.first { $0.id == "new-used-product" }
    #expect(product?.firstBaselinePending == false)
    #expect(result.state.priceBaselines.contains {
        $0.productID == "new-used-product" && $0.validSampleCount == 5
    })
    #expect(result.report.productLines.first {
        $0.productID == "new-used-product"
    }?.text.contains("首次基线：") == true)
}

@Test
func testOfficialHTMLParsingKeepsSameHostAndOriginalDate() {
    let listingHTML = """
    <a href="/news-detail/vala-kcar-coming-soon">
      <img alt="VALA Kcar Coming Soon">
    </a>
    <a href="https://outside.invalid/tracker">外站链接</a>
    """
    let links = HTMLArticleParser.links(
        in: Data(listingHTML.utf8),
        baseURL: URL(string: "https://www.vala.life/")!
    )
    #expect(links.count == 1)
    #expect(links.first?.title == "VALA Kcar Coming Soon")

    let articleHTML = """
    <title>VALA Kcar 纯电小房车</title>
    <script>{"datePublished":"2026-07-15T08:30:00+08:00"}</script>
    """
    let metadata = HTMLArticleParser.metadata(
        in: Data(articleHTML.utf8),
        fallbackTitle: "fallback"
    )
    #expect(metadata?.title == "VALA Kcar 纯电小房车")
    #expect(metadata?.publishedAt != nil)
}

@Test
func testMarketplaceBridgeUsesStrictOfficialDomainAllowlist() {
    let product = DefaultCatalog.products.first { $0.id == "mac-pro-2013" }!
    let links = MarketplaceBrowserBridge.searchLinks(for: product)
    #expect(!links.isEmpty)
    #expect(links.allSatisfy { $0.url.host == "www.goofish.com" })
    #expect(ManualMarketplaceService.isAllowedListingURL(
        URL(string: "https://www.goofish.com/item?id=1")!
    ))
    #expect(!ManualMarketplaceService.isAllowedListingURL(
        URL(string: "https://evilgoofish.com/item?id=1")!
    ))
}

@Test
func testNewInsufficientBaselineDoesNotHideQualifiedBaseline() {
    var state = DefaultCatalog.makeState()
    state.priceBaselines.append(PriceBaseline(
        id: "new-insufficient",
        productID: "mac-pro-2013",
        variantID: "12c-d700",
        groupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original",
        groupLabel: "临时小样本",
        windowStart: now.addingTimeInterval(-86_400),
        windowEnd: now,
        capturedAt: now.addingTimeInterval(60),
        validSampleCount: 1,
        averageListingPriceCNY: nil,
        medianListingPriceCNY: nil,
        p25ListingPriceCNY: nil,
        p75ListingPriceCNY: nil,
        reliability: .insufficient,
        initialBaselineCompleted: true
    ))
    let product = state.products.first { $0.id == "mac-pro-2013" }!
    #expect(
        PriceFieldRenderer.render(
            product: product,
            baselines: state.priceBaselines
        ) == "二手中位价¥4050（n=5）"
    )
}

@Test
func testSourceSuccessClearsPreviousFailure() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("IWantFailureTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = StateStore(paths: DataPaths(root: directory))
    try store.save(DefaultCatalog.makeState())
    let engine = MonitoringEngine(store: store)
    let failed = try engine.run(
        now: now,
        additionalBatch: IngestionBatch(sourceFailures: [
            SourceFailure(
                id: "failure-demo",
                sourceName: "demo-source",
                message: "测试来源暂时失败",
                occurredAt: now,
                consecutiveCount: 1,
                affectsMonitoring: true
            )
        ])
    )
    #expect(failed.state.sourceFailures.count == 1)

    let recovered = try engine.run(
        now: now.addingTimeInterval(60),
        additionalBatch: IngestionBatch(sourceSuccesses: ["demo-source"])
    )
    #expect(!recovered.state.sourceFailures.contains {
        $0.sourceName == "demo-source"
    })
}

@Test
func testSellerFollowUpRequires24HoursAndCanOnlyBeRecordedOnce() throws {
    let candidate = listing(id: "follow-up", price: 800)
    var conversation = sellerConversation(
        response: "型号和整机价格稍后确认",
        readAt: now
    )
    conversation.firstContactAt = now.addingTimeInterval(-25 * 60 * 60)
    let followed = try ManualMarketplaceService.recordFollowUp(
        listing: candidate,
        conversation: conversation,
        now: now
    )
    #expect(followed.followUpAt == now)
    #expect(
        followed.messages.last?.body
            == SellerContactPolicy.followUpQuestion(for: candidate)
    )
    #expect(throws: ManualMarketplaceError.self) {
        try ManualMarketplaceService.recordFollowUp(
            listing: candidate,
            conversation: followed,
            now: now.addingTimeInterval(60)
        )
    }
}

@Test
func testConversationAutomationPlannerQueuesOfficialLowPriceListing() {
    var state = DefaultCatalog.makeState()
    var candidate = listing(id: "automation-candidate", price: 3000)
    candidate.listingURL = URL(
        string: "https://www.goofish.com/item?id=automation-candidate"
    )!
    state.listings.append(candidate)

    let queue = ConversationAutomationPlanner.refresh(
        state: state,
        existing: ConversationAutomationQueue(),
        now: now
    )
    let task = queue.tasks.first { $0.listingID == candidate.id }
    #expect(task?.kind == .initialContact)
    #expect(task?.status == .draftReady)
    #expect(task?.targetURL.host == "www.goofish.com")
    #expect(task?.message.contains("准确型号") == true)
}

@Test
func testAutomationSentAndReplyEventsUpdateConversation() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("IWantAutomationTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = StateStore(paths: DataPaths(root: directory))
    var state = DefaultCatalog.makeState()
    var candidate = listing(id: "automation-flow", price: 3000)
    candidate.listingURL = URL(
        string: "https://www.goofish.com/item?id=automation-flow"
    )!
    state.listings.append(candidate)
    try store.save(state)

    let service = ConversationAutomationService(stateStore: store)
    let queued = try service.enqueue(listingID: candidate.id, now: now)
    let task = queued.tasks.first { $0.listingID == candidate.id }!
    let sent = try service.apply(ConversationAutomationEvent(
        taskID: task.id,
        outcome: .sent,
        occurredAt: now,
        conversationURL: URL(string: "https://www.goofish.com/im")
    ))
    #expect(sent.queue.tasks.first { $0.id == task.id }?.status == .waitingForReply)
    #expect(sent.state.sellerConversations.contains {
        $0.listingID == candidate.id && $0.messages.count == 1
    })

    let replied = try service.apply(ConversationAutomationEvent(
        taskID: task.id,
        outcome: .replyCaptured,
        occurredAt: now.addingTimeInterval(60),
        reply: "型号是 12 核双 D700，页面价格是整机价，支持验货宝。",
        observedMessageFingerprints: ["reply-fingerprint"]
    ))
    #expect(replied.queue.tasks.first { $0.id == task.id }?.status == .replyCaptured)
    #expect(replied.state.sellerConversations.first {
        $0.listingID == candidate.id
    }?.messages.last?.sentBySeller == true)
}

private func listing(
    id: String,
    price: Decimal,
    productID: String = "mac-pro-2013",
    variantID: String = "12c-d700",
    groupKey: String = "12c-e5-2697v2-64gb-1tb-dual-d700-original",
    groupLabel: String = "12核 E5-2697 v2、64GB、1TB、双D700整机"
) -> MarketplaceListing {
    MarketplaceListing(
        id: id,
        platform: "xianyu",
        productID: productID,
        variantID: variantID,
        sellerID: "seller-\(id)",
        title: "Mac Pro \(id)",
        description: "12核 64GB 1TB 双D700 整机 \(id)",
        listingURL: URL(string: "https://example.invalid/listing/\(id)")!,
        priceCNY: price,
        groupKey: groupKey,
        groupLabel: groupLabel,
        condition: .good,
        completeness: "整机",
        warrantyStatus: "无保",
        repairStatus: "未确认",
        configurationOrigin: "原厂",
        primaryImageFingerprint: "image-\(id)",
        isWholeProductPrice: true,
        isExcludedCategory: false,
        isSeverelyIncomplete: false,
        status: .active,
        firstObservedAt: now.addingTimeInterval(-60),
        lastObservedAt: now,
        sourcePublishedAt: now.addingTimeInterval(-60)
    )
}

private func baseline(average: Decimal) -> PriceBaseline {
    PriceBaseline(
        id: "baseline",
        productID: "mac-pro-2013",
        variantID: "12c-d700",
        groupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original",
        groupLabel: "Mac Pro group",
        windowStart: now.addingTimeInterval(-13 * 86_400),
        windowEnd: now,
        capturedAt: now,
        validSampleCount: 5,
        averageListingPriceCNY: average,
        medianListingPriceCNY: average,
        p25ListingPriceCNY: average,
        p75ListingPriceCNY: average,
        reliability: .limited,
        initialBaselineCompleted: true
    )
}

private func sellerConversation(response: String, readAt: Date?) -> SellerConversation {
    SellerConversation(
        id: "conversation",
        listingID: "candidate",
        sellerID: "seller-candidate",
        firstContactAt: now.addingTimeInterval(-600),
        messages: [
            SellerMessage(
                id: "question",
                sentBySeller: false,
                body: "请问准确型号、整机价格和维修状态？是否支持验货宝？",
                sentAt: now.addingTimeInterval(-120),
                ourMessageReadAt: readAt
            ),
            SellerMessage(
                id: "reply",
                sentBySeller: true,
                body: response,
                sentAt: now.addingTimeInterval(-60),
                ourMessageReadAt: readAt
            )
        ],
        classification: .noReply,
        classificationReason: "",
        confirmsExactProduct: false,
        confirmsWholeProductPrice: false,
        confirmsKeyStatus: false,
        supportsPlatformProtection: false,
        evidenceAttachmentCount: 0
    )
}

private func productUpdate(
    id: String,
    kind: EvidenceKind = .official
) -> ProductUpdate {
    let evidence = SourceEvidence(
        id: "evidence-\(id)",
        title: "原始公告",
        publisher: "品牌官网",
        sourceURL: URL(string: "https://example.invalid/original")!,
        originalPublishedAt: now,
        fetchedAt: now,
        grade: .a,
        kind: kind,
        independentSourceKey: "brand-original"
    )
    return ProductUpdate(
        id: id,
        productID: "xiaomi-smart-storage",
        fact: "官方公布新的交付日期",
        impact: "等待决策发生变化",
        isRumor: false,
        evidence: [evidence],
        firstObservedAt: now,
        lastObservedAt: now,
        contentFingerprint: "same-stable-content"
    )
}

private func write(batch: IngestionBatch, to url: URL) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(batch).write(to: url, options: [.atomic])
}
