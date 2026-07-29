import Foundation
import IWantCore

@main
struct IWantRuleChecks {
    static func main() {
        do {
            var passed = 0
            try run("11 个默认产品") {
                try require(DefaultCatalog.products.count == 11)
                try require(Set(DefaultCatalog.products.map(\.id)).count == 11)
            }
            passed += 1
            try run("严格无更新格式与价格字段") {
                let report = ReportGenerator.make(
                    state: DefaultCatalog.makeState(),
                    updatesThisRun: [],
                    marketSummaries: [:],
                    opportunitiesThisRun: [],
                    now: checkNow
                )
                try require(report.productLines.count == 11)
                try require(report.productLines.allSatisfy {
                    $0.text.hasSuffix("｜无新信息") && !$0.text.hasSuffix("。")
                })
                try require(report.body.contains("二手中位价¥4050（n=5）"))
            }
            passed += 1
            try run("14 日挂牌统计") {
                let prices = [2999, 3980, 4050, 4200, 4401]
                let baseline = MarketplaceStatistics.baselines(
                    listings: prices.enumerated().map {
                        makeListing(id: "stats-\($0.offset)", price: Decimal($0.element))
                    },
                    now: checkNow
                ).first
                try require(baseline?.averageListingPriceCNY == 3926)
                try require(baseline?.medianListingPriceCNY == 4050)
                try require(baseline?.p25ListingPriceCNY == 3980)
                try require(baseline?.p75ListingPriceCNY == 4200)
            }
            passed += 1
            try run("样本不足不计算均价") {
                let baseline = MarketplaceStatistics.baselines(
                    listings: [3000, 3200, 3400, 3600].enumerated().map {
                        makeListing(id: "small-\($0.offset)", price: Decimal($0.element))
                    },
                    now: checkNow
                ).first
                try require(baseline?.validSampleCount == 4)
                try require(baseline?.averageListingPriceCNY == nil)
            }
            passed += 1
            try run("低价分段") {
                let baseline = makeBaseline(average: 1000)
                try require(MarketplaceStatistics.assess(
                    listingPrice: 950,
                    against: baseline
                )?.band == .slightlyBelow)
                try require(MarketplaceStatistics.assess(
                    listingPrice: 850,
                    against: baseline
                )?.band == .worthWatching)
                try require(MarketplaceStatistics.assess(
                    listingPrice: 700,
                    against: baseline
                )?.band == .potentialOpportunity)
                try require(MarketplaceStatistics.assess(
                    listingPrice: 600,
                    against: baseline
                )?.band == .anomalouslyLow)
            }
            passed += 1
            try run("自动回复不算人工确认") {
                let automatic = makeConversation(
                    response: "亲，商品还在的，喜欢可以直接拍",
                    readAt: nil
                )
                try require(SellerReplyClassifier.classify(automatic).0 == .automatic)
                let human = makeConversation(
                    response: "型号是12核双D700，页面价格是整机价格，支持验货宝。",
                    readAt: checkNow
                )
                try require(SellerReplyClassifier.classify(human).0 == .human)
            }
            passed += 1
            try run("机会必须经过人工回复与全部门槛") {
                var conversation = makeConversation(
                    response: "型号是12核双D700，页面价格是整机价格，支持验货宝。",
                    readAt: checkNow
                )
                conversation.classification = .automatic
                let rejected = OpportunityEvaluator.evaluate(
                    listing: makeListing(id: "candidate", price: 800),
                    baseline: makeBaseline(average: 1000),
                    conversation: conversation,
                    wasFirstObservedThisRun: true,
                    now: checkNow
                )
                try require(rejected == nil)
                conversation.classification = .human
                conversation.confirmsExactProduct = true
                conversation.confirmsWholeProductPrice = true
                conversation.confirmsKeyStatus = true
                conversation.supportsPlatformProtection = true
                let accepted = OpportunityEvaluator.evaluate(
                    listing: makeListing(id: "candidate", price: 800),
                    baseline: makeBaseline(average: 1000),
                    conversation: conversation,
                    wasFirstObservedThisRun: false,
                    now: checkNow
                )
                try require(accepted != nil)
            }
            passed += 1
            try run("噪声商品清洗") {
                var wanted = makeListing(id: "wanted", price: 3000)
                wanted.title = "高价求购 Mac Pro"
                try require(ListingCleaner.normalize(wanted).isExcludedCategory)
                try require(ListingCleaner.normalize(
                    makeListing(id: "one-yuan", price: 1)
                ).isExcludedCategory)
            }
            passed += 1
            try run("增量运行不重复输出") {
                let directory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("IWantChecks-\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: directory) }
                let store = StateStore(paths: DataPaths(root: directory))
                try store.prepareDirectories()
                let batch = IngestionBatch(updates: [makeUpdate(id: "first")])
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                try encoder.encode(batch).write(
                    to: store.paths.inboxDirectory.appendingPathComponent("batch.json"),
                    options: [.atomic]
                )
                let engine = MonitoringEngine(store: store)
                try require(try engine.run(now: checkNow).report.updatedProductCount == 1)
                try require(try engine.run(
                    now: checkNow.addingTimeInterval(60)
                ).report.updatedProductCount == 0)
            }
            passed += 1
            try run("状态引用和暂停模块校验") {
                try require(StateValidator.validate(DefaultCatalog.makeState()).isEmpty)
                try require(BuiltInSourceModules.suspended.count == 2)
                try require(BuiltInSourceModules.live.count == 7)
            }
            passed += 1
            try run("自然描述模糊定位与防混淆") {
                let macMatches = ProductLocator.locate(
                    "帮我找苹果那台圆筒形的老电脑，12 核双 D700",
                    in: DefaultCatalog.products
                )
                try require(macMatches.first?.product.id == "mac-pro-2013")
                let chargerMatches = ProductLocator.locate(
                    "谷歌第二代无线充电底座",
                    in: DefaultCatalog.products
                )
                try require(chargerMatches.first?.product.id == "pixel-stand-2")
                let confusingMatches = ProductLocator.locate(
                    "小米昆仑",
                    in: DefaultCatalog.products
                )
                try require(!confusingMatches.contains {
                    $0.product.id == "xiaomi-skynomad"
                })
            }
            passed += 1
            try run("追踪商品增删改与关联清理") {
                var state = DefaultCatalog.makeState()
                let created = try WatchlistEditor.add(
                    TrackedProductInput(
                        name: "Sony 新款头戴耳机",
                        category: .released,
                        marketplaceEnabled: true,
                        aliases: ["索尼头戴耳机"]
                    ),
                    to: &state,
                    now: checkNow
                )
                let updated = try WatchlistEditor.update(
                    productID: created.id,
                    with: TrackedProductInput(
                        name: "Sony 新款降噪头戴耳机",
                        category: .released,
                        enabled: false,
                        marketplaceEnabled: true,
                        aliases: ["索尼头戴耳机", "Sony ANC"],
                        variants: ["标准版", "限定版"]
                    ),
                    in: &state,
                    now: checkNow.addingTimeInterval(60)
                )
                try require(updated.id == created.id)
                try require(!updated.enabled)
                try require(updated.variants.count == 2)
                try WatchlistEditor.delete(productID: created.id, from: &state)
                try require(!state.products.contains { $0.id == created.id })
                try require(!StateValidator.validate(state).contains {
                    $0.severity == .error
                })
            }
            passed += 1
            try run("RSS 解析与原始发布日期") {
                let xml = """
                <?xml version="1.0" encoding="UTF-8"?>
                <rss version="2.0"><channel><item>
                  <guid>official-1</guid>
                  <title>Pixel Stand 2 gets an update</title>
                  <link>https://example.invalid/pixel-stand-2</link>
                  <description>Official product update.</description>
                  <pubDate>Wed, 29 Jul 2026 01:00:00 +0000</pubDate>
                </item></channel></rss>
                """
                let items = try FeedParser.parse(
                    Data(xml.utf8),
                    baseURL: URL(string: "https://example.invalid/feed")!
                )
                try require(items.count == 1)
                try require(items[0].id == "official-1")
                try require(items[0].title == "Pixel Stand 2 gets an update")
                try require(
                    items[0].url.absoluteString == "https://example.invalid/pixel-stand-2"
                )
                try require(items[0].publishedAt > checkNow)
            }
            passed += 1
            try run("官网 HTML 链接与发布日期解析") {
                let listingHTML = """
                <html><body>
                  <a href="/news-detail/vala-kcar-coming-soon">
                    <img alt="VALA Kcar Coming Soon">
                  </a>
                  <a href="https://outside.invalid/tracker">外站链接</a>
                </body></html>
                """
                let links = HTMLArticleParser.links(
                    in: Data(listingHTML.utf8),
                    baseURL: URL(string: "https://www.vala.life/")!
                )
                try require(links.count == 1)
                try require(links[0].title == "VALA Kcar Coming Soon")
                let articleHTML = """
                <html><head>
                  <title>VALA Kcar 纯电小房车</title>
                  <script type="application/ld+json">
                    {"datePublished":"2026-07-15T08:30:00+08:00"}
                  </script>
                </head></html>
                """
                let metadata = HTMLArticleParser.metadata(
                    in: Data(articleHTML.utf8),
                    fallbackTitle: "fallback"
                )
                try require(metadata?.title == "VALA Kcar 纯电小房车")
                try require(metadata?.publishedAt != nil)
            }
            passed += 1
            try run("闲鱼官方链接白名单与检索桥接") {
                let product = try requireValue(
                    DefaultCatalog.products.first { $0.id == "mac-pro-2013" }
                )
                let links = MarketplaceBrowserBridge.searchLinks(for: product)
                try require(!links.isEmpty)
                try require(links.allSatisfy { $0.url.host == "www.goofish.com" })
                try require(links.allSatisfy { $0.url.path == "/search" })
                try require(ManualMarketplaceService.isAllowedListingURL(
                    URL(string: "https://www.goofish.com/item?id=1")!
                ))
                try require(!ManualMarketplaceService.isAllowedListingURL(
                    URL(string: "https://evilgoofish.com/item?id=1")!
                ))
            }
            passed += 1
            try run("新小样本不遮蔽已合格价格基线") {
                var state = DefaultCatalog.makeState()
                state.priceBaselines.append(PriceBaseline(
                    id: "new-insufficient",
                    productID: "mac-pro-2013",
                    variantID: "12c-d700",
                    groupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original",
                    groupLabel: "临时小样本",
                    windowStart: checkNow.addingTimeInterval(-86_400),
                    windowEnd: checkNow,
                    capturedAt: checkNow.addingTimeInterval(60),
                    validSampleCount: 1,
                    averageListingPriceCNY: nil,
                    medianListingPriceCNY: nil,
                    p25ListingPriceCNY: nil,
                    p75ListingPriceCNY: nil,
                    reliability: .insufficient,
                    initialBaselineCompleted: true
                ))
                let product = try requireValue(
                    state.products.first { $0.id == "mac-pro-2013" }
                )
                try require(
                    PriceFieldRenderer.render(
                        product: product,
                        baselines: state.priceBaselines
                    ) == "二手中位价¥4050（n=5）"
                )
            }
            passed += 1
            try run("来源恢复后清除连续故障") {
                let directory = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "IWantFailureChecks-\(UUID().uuidString)",
                        isDirectory: true
                    )
                defer { try? FileManager.default.removeItem(at: directory) }
                let store = StateStore(paths: DataPaths(root: directory))
                try store.save(DefaultCatalog.makeState())
                let failure = SourceFailure(
                    id: "failure-demo",
                    sourceName: "demo-source",
                    message: "测试来源暂时失败",
                    occurredAt: checkNow,
                    consecutiveCount: 1,
                    affectsMonitoring: true
                )
                let engine = MonitoringEngine(store: store)
                let failed = try engine.run(
                    now: checkNow,
                    additionalBatch: IngestionBatch(sourceFailures: [failure])
                )
                try require(
                    failed.state.sourceFailures.first?.sourceName == "demo-source"
                )
                let recovered = try engine.run(
                    now: checkNow.addingTimeInterval(60),
                    additionalBatch: IngestionBatch(
                        sourceSuccesses: ["demo-source"]
                    )
                )
                try require(
                    !recovered.state.sourceFailures.contains {
                        $0.sourceName == "demo-source"
                    }
                )
            }
            passed += 1
            try run("卖家补问需满 24 小时且最多一次") {
                let listing = makeListing(id: "follow-up", price: 800)
                var conversation = makeConversation(
                    response: "型号和整机价格稍后确认",
                    readAt: checkNow
                )
                conversation.firstContactAt = checkNow.addingTimeInterval(-25 * 60 * 60)
                let followed = try ManualMarketplaceService.recordFollowUp(
                    listing: listing,
                    conversation: conversation,
                    now: checkNow
                )
                try require(followed.followUpAt == checkNow)
                try require(
                    followed.messages.last?.body
                        == SellerContactPolicy.followUpQuestion(for: listing)
                )
                do {
                    _ = try ManualMarketplaceService.recordFollowUp(
                        listing: listing,
                        conversation: followed,
                        now: checkNow.addingTimeInterval(60)
                    )
                    try require(false)
                } catch ManualMarketplaceError.followUpAlreadyRecorded {
                    // Expected.
                }
            }
            passed += 1
            try run("闲鱼会话任务只进入官方网页并保留发送确认") {
                var state = DefaultCatalog.makeState()
                var candidate = makeListing(id: "automation", price: 3000)
                candidate.listingURL = URL(
                    string: "https://www.goofish.com/item?id=automation"
                )!
                state.listings.append(candidate)
                let queue = ConversationAutomationPlanner.refresh(
                    state: state,
                    existing: ConversationAutomationQueue(),
                    now: checkNow
                )
                let task = try requireValue(
                    queue.tasks.first { $0.listingID == candidate.id }
                )
                try require(task.targetURL.host == "www.goofish.com")
                try require(task.status == .draftReady)
                try require(task.message.contains("准确型号"))
            }
            passed += 1
            try run("自动会话首次发送记录不会伪造卖家回复") {
                var candidate = makeListing(id: "first-contact", price: 3000)
                candidate.listingURL = URL(
                    string: "https://www.goofish.com/item?id=first-contact"
                )!
                let conversation = try ManualMarketplaceService.recordInitialContact(
                    listing: candidate,
                    existingConversation: nil,
                    allConversations: [],
                    now: checkNow
                )
                try require(conversation.messages.count == 1)
                try require(conversation.messages[0].sentBySeller == false)
                try require(conversation.classification == .noReply)
            }
            passed += 1
            print("规则检查通过：\(passed)/\(passed)")
        } catch {
            FileHandle.standardError.write(Data("规则检查失败：\(error)\n".utf8))
            exit(1)
        }
    }

    private static func run(_ name: String, body: () throws -> Void) throws {
        do {
            try body()
            print("✓ \(name)")
        } catch {
            throw CheckError.failed(name)
        }
    }

    private static func require(_ condition: @autoclosure () throws -> Bool) throws {
        guard try condition() else { throw CheckError.assertion }
    }

    private static func requireValue<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckError.assertion }
        return value
    }
}

private enum CheckError: Error {
    case assertion
    case failed(String)
}

private let checkNow = Date(timeIntervalSince1970: 1_775_001_600)

private func makeListing(id: String, price: Decimal) -> MarketplaceListing {
    MarketplaceListing(
        id: id,
        platform: "xianyu",
        productID: "mac-pro-2013",
        variantID: "12c-d700",
        sellerID: "seller-\(id)",
        title: "Mac Pro \(id)",
        description: "12核 64GB 1TB 双D700 整机 \(id)",
        listingURL: URL(string: "https://example.invalid/\(id)")!,
        priceCNY: price,
        groupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original",
        groupLabel: "12核 E5-2697 v2、64GB、1TB、双D700整机",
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
        firstObservedAt: checkNow.addingTimeInterval(-60),
        lastObservedAt: checkNow,
        sourcePublishedAt: checkNow.addingTimeInterval(-60)
    )
}

private func makeBaseline(average: Decimal) -> PriceBaseline {
    PriceBaseline(
        id: "baseline",
        productID: "mac-pro-2013",
        variantID: "12c-d700",
        groupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original",
        groupLabel: "Mac Pro",
        windowStart: checkNow.addingTimeInterval(-13 * 86_400),
        windowEnd: checkNow,
        capturedAt: checkNow,
        validSampleCount: 5,
        averageListingPriceCNY: average,
        medianListingPriceCNY: average,
        p25ListingPriceCNY: average,
        p75ListingPriceCNY: average,
        reliability: .limited,
        initialBaselineCompleted: true
    )
}

private func makeConversation(response: String, readAt: Date?) -> SellerConversation {
    SellerConversation(
        id: "conversation",
        listingID: "candidate",
        sellerID: "seller",
        firstContactAt: checkNow.addingTimeInterval(-600),
        messages: [
            SellerMessage(
                id: "question",
                sentBySeller: false,
                body: "请问型号、整机价格和维修状态？",
                sentAt: checkNow.addingTimeInterval(-120),
                ourMessageReadAt: readAt
            ),
            SellerMessage(
                id: "reply",
                sentBySeller: true,
                body: response,
                sentAt: checkNow.addingTimeInterval(-60),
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

private func makeUpdate(id: String) -> ProductUpdate {
    ProductUpdate(
        id: id,
        productID: "xiaomi-smart-storage",
        fact: "官方公布新的交付日期",
        impact: "等待决策发生变化",
        isRumor: false,
        evidence: [
            SourceEvidence(
                id: "evidence-\(id)",
                title: "原始公告",
                publisher: "品牌官网",
                sourceURL: URL(string: "https://example.invalid/original")!,
                originalPublishedAt: checkNow,
                fetchedAt: checkNow,
                grade: .a,
                kind: .official,
                independentSourceKey: "brand"
            )
        ],
        firstObservedAt: checkNow,
        lastObservedAt: checkNow,
        contentFingerprint: "stable-content"
    )
}
