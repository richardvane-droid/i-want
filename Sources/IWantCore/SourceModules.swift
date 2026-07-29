import Foundation

public protocol SourceModule: Sendable {
    var id: String { get }
    var displayName: String { get }
    func collect(since: Date, now: Date) async throws -> IngestionBatch
}

public struct SuspendedCalendarSource: SourceModule {
    public let id: String
    public let displayName: String

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }

    public func collect(since: Date, now: Date) async throws -> IngestionBatch {
        // Interface is intentionally preserved while collection is paused.
        // No placeholders, OCR, mirroring, snapshots, or substitute sources are produced.
        IngestionBatch()
    }
}

public enum BuiltInSourceModules {
    public static let live: [any SourceModule] = [
        OfficialFeedSourceModule(definition: FeedSourceDefinition(
            id: "apple-newsroom",
            displayName: "Apple Newsroom",
            endpoint: URL(string: "https://www.apple.com/newsroom/rss-feed.rss")!,
            publisher: "Apple",
            rules: [
                ProductMatchRule(
                    productID: "apple-foldable",
                    terms: [
                        "foldable iphone",
                        "folding iphone",
                        "foldable phone",
                        "折叠 iphone",
                        "折叠式 iphone"
                    ]
                ),
                ProductMatchRule(
                    productID: "apple-studio-display-xdr-2026",
                    terms: ["studio display xdr"]
                ),
                ProductMatchRule(
                    productID: "apple-pro-display-xdr",
                    terms: ["pro display xdr"],
                    excludedTerms: ["studio display xdr"]
                )
            ]
        )),
        OfficialFeedSourceModule(definition: FeedSourceDefinition(
            id: "google-pixel-blog",
            displayName: "Google Pixel 官方博客",
            endpoint: URL(
                string: "https://blog.google/products-and-platforms/devices/pixel/rss/"
            )!,
            publisher: "Google",
            rules: [
                ProductMatchRule(
                    productID: "pixel-stand-2",
                    terms: [
                        "pixel stand 2",
                        "pixel stand (2nd gen)",
                        "second-generation pixel stand",
                        "2nd gen pixel stand"
                    ],
                    excludedTerms: ["pixel stand 1", "first-generation pixel stand"]
                )
            ]
        )),
        OfficialFeedSourceModule(definition: FeedSourceDefinition(
            id: "meta-newsroom",
            displayName: "Meta Newsroom",
            endpoint: URL(
                string: "https://about.fb.com/news/category/utility/recent-news/feed/"
            )!,
            publisher: "Meta",
            rules: [
                ProductMatchRule(
                    productID: "meta-rayban-display",
                    terms: [
                        "meta ray-ban display",
                        "ray-ban meta display",
                        "ray-ban display",
                        "meta neural band",
                        "neural band"
                    ],
                    excludedTerms: ["orion prototype"]
                )
            ]
        )),
        OfficialHTMLListingSourceModule(definition: HTMLListingSourceDefinition(
            id: "vala-official-news",
            displayName: "VALA 官方网站",
            listingURL: URL(string: "https://www.vala.life/")!,
            publisher: "VALA",
            rules: [
                ProductMatchRule(
                    productID: "vala-kcar",
                    terms: ["vala kcar", "纯电小房车"]
                )
            ],
            candidatePathPrefixes: ["/news-detail/"]
        )),
        OfficialHTMLListingSourceModule(definition: HTMLListingSourceDefinition(
            id: "huawei-consumer-news",
            displayName: "华为消费者业务官网",
            listingURL: URL(string: "https://consumer.huawei.com/en/press/")!,
            publisher: "Huawei",
            rules: [
                ProductMatchRule(
                    productID: "huawei-trifold",
                    terms: [
                        "huawei mate xt",
                        "huawei mate xts",
                        "mate xt ultimate design",
                        "mate xts ultimate design",
                        "tri-fold",
                        "trifold"
                    ]
                )
            ],
            candidatePathPrefixes: ["/en/press/news/", "/en/press/events/"]
        )),
        OfficialHTMLListingSourceModule(definition: HTMLListingSourceDefinition(
            id: "xiaomi-global",
            displayName: "小米全球官网",
            listingURL: URL(string: "https://www.mi.com/global")!,
            publisher: "Xiaomi",
            rules: [
                ProductMatchRule(
                    productID: "xiaomi-smart-storage",
                    terms: [
                        "xiaomi nas",
                        "xiaomi smart storage",
                        "小米 nas",
                        "小米智能存储"
                    ]
                ),
                ProductMatchRule(
                    productID: "xiaomi-skynomad",
                    terms: [
                        "xiaomi skynomad",
                        "xiaomi pop-up roof",
                        "小米原厂升顶帐篷",
                        "小米升顶帐篷"
                    ]
                )
            ],
            candidatePathPrefixes: ["/global/event/"]
        )),
        OfficialDocumentSourceModule(
            id: "starlink-mini-specification",
            displayName: "Starlink Mini 官方规格表",
            documentURL: URL(
                string: "https://starlink.com/public-files/specification_sheet_mini.pdf"
            )!,
            publisher: "Starlink",
            productID: "starlink-mini",
            fact: "Starlink Mini 官方规格表已更新",
            impact: "硬件规格文档发生变化；需核对尺寸、功耗、环境等级和配件兼容性"
        )
    ]

    public static let suspended: [any SourceModule] = [
        SuspendedCalendarSource(
            id: "xiaomi-new-product-calendar",
            displayName: "小米商城 App → 小米上新 → 上新日历"
        ),
        SuspendedCalendarSource(
            id: "sams-club-new-product-calendar",
            displayName: "山姆 App → 新品开箱 → 新品日历"
        )
    ]

    public static var all: [any SourceModule] {
        live + suspended
    }

    public static func configuredLive(
        vault: KeychainVault = KeychainVault()
    ) -> [any SourceModule] {
        var result = live
        if let credentials = try? RedditOAuthCredentials.load(from: vault) {
            result.append(RedditCommunitySourceModule(credentials: credentials))
        }
        return result
    }
}

public struct SourceCoordinator: Sendable {
    public init() {}

    public func collect(
        modules: [any SourceModule],
        since: Date,
        now: Date
    ) async -> IngestionBatch {
        await withTaskGroup(of: IngestionBatch.self, returning: IngestionBatch.self) { group in
            for module in modules {
                group.addTask {
                    do {
                        return try await module.collect(since: since, now: now)
                    } catch {
                        return IngestionBatch(sourceFailures: [
                            SourceFailure(
                                id: "failure-\(module.id)-\(Int(now.timeIntervalSince1970))",
                                sourceName: module.id,
                                message: "\(module.displayName)：\(error.localizedDescription)",
                                occurredAt: now,
                                consecutiveCount: 1,
                                affectsMonitoring: true
                            )
                        ])
                    }
                }
            }

            var result = IngestionBatch()
            for await batch in group {
                result.append(batch)
            }
            return result
        }
    }
}

public final class LiveMonitoringService: @unchecked Sendable {
    private let store: StateStore
    private let modules: [any SourceModule]
    private let coordinator: SourceCoordinator

    public init(
        store: StateStore,
        modules: [any SourceModule]? = nil,
        coordinator: SourceCoordinator = SourceCoordinator()
    ) {
        self.store = store
        self.modules = modules ?? BuiltInSourceModules.configuredLive()
        self.coordinator = coordinator
    }

    public func run(
        productID: String? = nil,
        now: Date = Date(),
        collectNetworkSources: Bool = true
    ) async throws -> RunResult {
        let state = try store.load()
        let activeModules = modules.filter {
            !state.settings.suspendedSourceModules.contains($0.id)
        }
        let additionalBatch: IngestionBatch
        if collectNetworkSources {
            let since = state.lastSuccessfulRunAt ?? now.addingTimeInterval(-7 * 24 * 60 * 60)
            additionalBatch = await coordinator.collect(
                modules: activeModules,
                since: since,
                now: now
            )
        } else {
            additionalBatch = IngestionBatch()
        }
        return try MonitoringEngine(store: store).run(
            productID: productID,
            now: now,
            additionalBatch: additionalBatch
        )
    }

    public func collect(now: Date = Date()) async throws -> IngestionBatch {
        let state = try store.load()
        let activeModules = modules.filter {
            !state.settings.suspendedSourceModules.contains($0.id)
        }
        let since = state.lastSuccessfulRunAt ?? now.addingTimeInterval(-7 * 24 * 60 * 60)
        return await coordinator.collect(modules: activeModules, since: since, now: now)
    }
}

private extension IngestionBatch {
    mutating func append(_ other: IngestionBatch) {
        updates.append(contentsOf: other.updates)
        communityDiscussions.append(contentsOf: other.communityDiscussions)
        featureSpeculations.append(contentsOf: other.featureSpeculations)
        listings.append(contentsOf: other.listings)
        sellerConversations.append(contentsOf: other.sellerConversations)
        sourceFailures.append(contentsOf: other.sourceFailures)
        sourceSuccesses = (sourceSuccesses ?? []) + (other.sourceSuccesses ?? [])
    }
}
