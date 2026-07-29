import Foundation

public enum ProductCategory: String, Codable, CaseIterable, Sendable {
    case upcoming
    case released
    case discontinued

    public var displayName: String {
        switch self {
        case .upcoming: "新品"
        case .released: "已上市"
        case .discontinued: "停产/绝版"
        }
    }
}

public enum EvidenceGrade: String, Codable, CaseIterable, Sendable {
    case a = "A"
    case b = "B"
    case c = "C"

    public var priority: Int {
        switch self {
        case .a: 3
        case .b: 2
        case .c: 1
        }
    }
}

public enum EvidenceKind: String, Codable, Sendable {
    case official
    case regulatory
    case originalMedia
    case firstPartyDocument
    case independentReport
    case communityPost
    case sellerClaim
    case searchSnippet
}

public enum PriceStatus: String, Codable, Sendable {
    case unannounced
    case announcedNotReleased
    case officialOnSale
    case marketplace
    case discontinuedNoMarketplace
}

public struct Money: Codable, Hashable, Sendable {
    public var amount: Decimal
    public var currency: String
    public var region: String

    public init(amount: Decimal, currency: String, region: String) {
        self.amount = amount
        self.currency = currency
        self.region = region
    }
}

public struct ProductAlias: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var value: String
    public var mayBeDifferentProject: Bool
    public var note: String?

    public init(id: String, value: String, mayBeDifferentProject: Bool = false, note: String? = nil) {
        self.id = id
        self.value = value
        self.mayBeDifferentProject = mayBeDifferentProject
        self.note = note
    }
}

public struct ProductVariant: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var priceStatus: PriceStatus
    public var officialPrice: Money?
    public var mainlandChinaOfficiallyAvailable: Bool
    public var primaryMarketplaceGroupKey: String?

    public init(
        id: String,
        name: String,
        priceStatus: PriceStatus,
        officialPrice: Money? = nil,
        mainlandChinaOfficiallyAvailable: Bool = true,
        primaryMarketplaceGroupKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.priceStatus = priceStatus
        self.officialPrice = officialPrice
        self.mainlandChinaOfficiallyAvailable = mainlandChinaOfficiallyAvailable
        self.primaryMarketplaceGroupKey = primaryMarketplaceGroupKey
    }
}

public struct TrackedProduct: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var category: ProductCategory
    public var enabled: Bool
    public var marketplaceEnabled: Bool
    public var aliases: [ProductAlias]
    public var variants: [ProductVariant]
    public var separationRules: [String]
    public var firstBaselinePending: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        name: String,
        category: ProductCategory,
        enabled: Bool = true,
        marketplaceEnabled: Bool,
        aliases: [ProductAlias] = [],
        variants: [ProductVariant],
        separationRules: [String] = [],
        firstBaselinePending: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.enabled = enabled
        self.marketplaceEnabled = marketplaceEnabled
        self.aliases = aliases
        self.variants = variants
        self.separationRules = separationRules
        self.firstBaselinePending = firstBaselinePending
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct SourceEvidence: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var publisher: String
    public var sourceURL: URL
    public var originalPublishedAt: Date
    public var fetchedAt: Date
    public var grade: EvidenceGrade
    public var kind: EvidenceKind
    public var independentSourceKey: String

    public init(
        id: String,
        title: String,
        publisher: String,
        sourceURL: URL,
        originalPublishedAt: Date,
        fetchedAt: Date,
        grade: EvidenceGrade,
        kind: EvidenceKind,
        independentSourceKey: String
    ) {
        self.id = id
        self.title = title
        self.publisher = publisher
        self.sourceURL = sourceURL
        self.originalPublishedAt = originalPublishedAt
        self.fetchedAt = fetchedAt
        self.grade = grade
        self.kind = kind
        self.independentSourceKey = independentSourceKey
    }
}

public struct ProductUpdate: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var variantID: String?
    public var fact: String
    public var impact: String
    public var isRumor: Bool
    public var evidence: [SourceEvidence]
    public var firstObservedAt: Date
    public var lastObservedAt: Date
    public var contentFingerprint: String

    public init(
        id: String,
        productID: String,
        variantID: String? = nil,
        fact: String,
        impact: String,
        isRumor: Bool,
        evidence: [SourceEvidence],
        firstObservedAt: Date,
        lastObservedAt: Date,
        contentFingerprint: String
    ) {
        self.id = id
        self.productID = productID
        self.variantID = variantID
        self.fact = fact
        self.impact = impact
        self.isRumor = isRumor
        self.evidence = evidence
        self.firstObservedAt = firstObservedAt
        self.lastObservedAt = lastObservedAt
        self.contentFingerprint = contentFingerprint
    }

    public var strongestGrade: EvidenceGrade {
        evidence.map(\.grade).max(by: { $0.priority < $1.priority }) ?? .c
    }
}

public struct CommunityDiscussion: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var title: String
    public var summary: String
    public var source: SourceEvidence
    public var hasVerifiableEvidence: Bool
    public var changesPurchaseDecision: Bool
    public var discussionRising: Bool
    public var firstObservedAt: Date
    public var lastObservedAt: Date
    public var contentFingerprint: String
}

public struct FeatureSpeculation: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var claim: String
    public var evidenceIDs: [String]
    public var firstObservedAt: Date
    public var lastObservedAt: Date
    public var contentFingerprint: String
}

public enum ListingCondition: String, Codable, Sendable {
    case sealed
    case likeNew
    case good
    case fair
    case poor
    case unknown
}

public enum ListingStatus: String, Codable, Sendable {
    case active
    case sold
    case removed
    case relisted
}

public struct MarketplaceListing: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var platform: String
    public var productID: String
    public var variantID: String
    public var sellerID: String
    public var title: String
    public var description: String
    public var listingURL: URL
    public var priceCNY: Decimal
    public var groupKey: String
    public var groupLabel: String
    public var condition: ListingCondition
    public var completeness: String
    public var warrantyStatus: String
    public var repairStatus: String
    public var configurationOrigin: String
    public var primaryImageFingerprint: String
    public var isWholeProductPrice: Bool
    public var isExcludedCategory: Bool
    public var isSeverelyIncomplete: Bool
    public var status: ListingStatus
    public var firstObservedAt: Date
    public var lastObservedAt: Date
    public var sourcePublishedAt: Date?

    public init(
        id: String,
        platform: String,
        productID: String,
        variantID: String,
        sellerID: String,
        title: String,
        description: String,
        listingURL: URL,
        priceCNY: Decimal,
        groupKey: String,
        groupLabel: String,
        condition: ListingCondition,
        completeness: String,
        warrantyStatus: String,
        repairStatus: String,
        configurationOrigin: String,
        primaryImageFingerprint: String,
        isWholeProductPrice: Bool,
        isExcludedCategory: Bool,
        isSeverelyIncomplete: Bool,
        status: ListingStatus,
        firstObservedAt: Date,
        lastObservedAt: Date,
        sourcePublishedAt: Date? = nil
    ) {
        self.id = id
        self.platform = platform
        self.productID = productID
        self.variantID = variantID
        self.sellerID = sellerID
        self.title = title
        self.description = description
        self.listingURL = listingURL
        self.priceCNY = priceCNY
        self.groupKey = groupKey
        self.groupLabel = groupLabel
        self.condition = condition
        self.completeness = completeness
        self.warrantyStatus = warrantyStatus
        self.repairStatus = repairStatus
        self.configurationOrigin = configurationOrigin
        self.primaryImageFingerprint = primaryImageFingerprint
        self.isWholeProductPrice = isWholeProductPrice
        self.isExcludedCategory = isExcludedCategory
        self.isSeverelyIncomplete = isSeverelyIncomplete
        self.status = status
        self.firstObservedAt = firstObservedAt
        self.lastObservedAt = lastObservedAt
        self.sourcePublishedAt = sourcePublishedAt
    }

    public var isValidPriceSample: Bool {
        !isExcludedCategory
            && !isSeverelyIncomplete
            && isWholeProductPrice
            && priceCNY > 1
    }

    public var crossDayDeduplicationKey: String {
        StableFingerprint.make([
            sellerID,
            primaryImageFingerprint,
            description.normalizedForFingerprint
        ])
    }
}

public enum SampleReliability: String, Codable, Sendable {
    case insufficient
    case limited
    case relativelyStable

    public static func from(count: Int) -> Self {
        if count < 5 { return .insufficient }
        if count < 10 { return .limited }
        return .relativelyStable
    }

    public var displayName: String {
        switch self {
        case .insufficient: "样本不足"
        case .limited: "有限样本"
        case .relativelyStable: "相对稳定参考"
        }
    }
}

public struct MarketplacePriceGroup: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var variantID: String
    public var groupKey: String
    public var groupLabel: String
}

public struct PriceBaseline: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var variantID: String
    public var groupKey: String
    public var groupLabel: String
    public var windowStart: Date
    public var windowEnd: Date
    public var capturedAt: Date
    public var validSampleCount: Int
    public var averageListingPriceCNY: Decimal?
    public var medianListingPriceCNY: Decimal?
    public var p25ListingPriceCNY: Decimal?
    public var p75ListingPriceCNY: Decimal?
    public var reliability: SampleReliability
    public var initialBaselineCompleted: Bool

    public init(
        id: String,
        productID: String,
        variantID: String,
        groupKey: String,
        groupLabel: String,
        windowStart: Date,
        windowEnd: Date,
        capturedAt: Date,
        validSampleCount: Int,
        averageListingPriceCNY: Decimal?,
        medianListingPriceCNY: Decimal?,
        p25ListingPriceCNY: Decimal?,
        p75ListingPriceCNY: Decimal?,
        reliability: SampleReliability,
        initialBaselineCompleted: Bool
    ) {
        self.id = id
        self.productID = productID
        self.variantID = variantID
        self.groupKey = groupKey
        self.groupLabel = groupLabel
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.capturedAt = capturedAt
        self.validSampleCount = validSampleCount
        self.averageListingPriceCNY = averageListingPriceCNY
        self.medianListingPriceCNY = medianListingPriceCNY
        self.p25ListingPriceCNY = p25ListingPriceCNY
        self.p75ListingPriceCNY = p75ListingPriceCNY
        self.reliability = reliability
        self.initialBaselineCompleted = initialBaselineCompleted
    }
}

public enum SellerReplyClassification: String, Codable, Sendable {
    case automatic
    case suspectedAutomatic
    case human
    case noReply

    public var displayName: String {
        switch self {
        case .automatic: "自动回复"
        case .suspectedAutomatic: "疑似自动回复"
        case .human: "人工回复"
        case .noReply: "未回复"
        }
    }
}

public struct SellerMessage: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var sentBySeller: Bool
    public var body: String
    public var sentAt: Date
    public var ourMessageReadAt: Date?

    public init(
        id: String,
        sentBySeller: Bool,
        body: String,
        sentAt: Date,
        ourMessageReadAt: Date?
    ) {
        self.id = id
        self.sentBySeller = sentBySeller
        self.body = body
        self.sentAt = sentAt
        self.ourMessageReadAt = ourMessageReadAt
    }
}

public struct SellerConversation: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var listingID: String
    public var sellerID: String
    public var firstContactAt: Date
    public var followUpAt: Date?
    public var messages: [SellerMessage]
    public var classification: SellerReplyClassification
    public var classificationReason: String
    public var confirmsExactProduct: Bool
    public var confirmsWholeProductPrice: Bool
    public var confirmsKeyStatus: Bool
    public var supportsPlatformProtection: Bool
    public var evidenceAttachmentCount: Int

    public init(
        id: String,
        listingID: String,
        sellerID: String,
        firstContactAt: Date,
        followUpAt: Date? = nil,
        messages: [SellerMessage],
        classification: SellerReplyClassification,
        classificationReason: String,
        confirmsExactProduct: Bool,
        confirmsWholeProductPrice: Bool,
        confirmsKeyStatus: Bool,
        supportsPlatformProtection: Bool,
        evidenceAttachmentCount: Int
    ) {
        self.id = id
        self.listingID = listingID
        self.sellerID = sellerID
        self.firstContactAt = firstContactAt
        self.followUpAt = followUpAt
        self.messages = messages
        self.classification = classification
        self.classificationReason = classificationReason
        self.confirmsExactProduct = confirmsExactProduct
        self.confirmsWholeProductPrice = confirmsWholeProductPrice
        self.confirmsKeyStatus = confirmsKeyStatus
        self.supportsPlatformProtection = supportsPlatformProtection
        self.evidenceAttachmentCount = evidenceAttachmentCount
    }
}

public enum OpportunityRisk: String, Codable, Sendable {
    case normal
    case inspectionRequired
    case anomalouslyLow
}

public struct VerifiedOpportunity: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var listingID: String
    public var baselineID: String
    public var deviation: Decimal
    public var risk: OpportunityRisk
    public var verifiedAt: Date
}

public struct RiskAlert: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String?
    public var listingID: String?
    public var title: String
    public var detail: String
    public var createdAt: Date
    public var resolvedAt: Date?
}

public struct SourceFailure: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var sourceName: String
    public var message: String
    public var occurredAt: Date
    public var consecutiveCount: Int
    public var affectsMonitoring: Bool

    public init(
        id: String,
        sourceName: String,
        message: String,
        occurredAt: Date,
        consecutiveCount: Int,
        affectsMonitoring: Bool
    ) {
        self.id = id
        self.sourceName = sourceName
        self.message = message
        self.occurredAt = occurredAt
        self.consecutiveCount = consecutiveCount
        self.affectsMonitoring = affectsMonitoring
    }
}

public struct ProductReportLine: Codable, Hashable, Identifiable, Sendable {
    public var id: String { productID }
    public var productID: String
    public var text: String
    public var hasUpdate: Bool
}

public struct RollingReport: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var generatedAt: Date
    public var productLines: [ProductReportLine]
    public var conclusion: String
    public var body: String
    public var updatedProductCount: Int
    public var verifiedOpportunityCount: Int
}

public enum NotificationLevel: String, Codable, CaseIterable, Sendable {
    case importantOnly
    case allQualifying
    case off
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var scheduleHour: Int
    public var scheduleMinute: Int
    public var scheduleTimeZoneID: String
    public var notificationLevel: NotificationLevel
    public var localDataDirectory: String?
    public var suspendedSourceModules: [String]

    public init(
        scheduleHour: Int = 9,
        scheduleMinute: Int = 0,
        scheduleTimeZoneID: String = "Asia/Shanghai",
        notificationLevel: NotificationLevel = .importantOnly,
        localDataDirectory: String? = nil,
        suspendedSourceModules: [String] = [
            "xiaomi-new-product-calendar",
            "sams-club-new-product-calendar"
        ]
    ) {
        self.scheduleHour = scheduleHour
        self.scheduleMinute = scheduleMinute
        self.scheduleTimeZoneID = scheduleTimeZoneID
        self.notificationLevel = notificationLevel
        self.localDataDirectory = localDataDirectory
        self.suspendedSourceModules = suspendedSourceModules
    }
}

public struct MonitoringState: Codable, Sendable {
    public var schemaVersion: Int
    public var products: [TrackedProduct]
    public var updates: [ProductUpdate]
    public var communityDiscussions: [CommunityDiscussion]
    public var featureSpeculations: [FeatureSpeculation]
    public var listings: [MarketplaceListing]
    public var priceBaselines: [PriceBaseline]
    public var sellerConversations: [SellerConversation]
    public var verifiedOpportunities: [VerifiedOpportunity]
    public var riskAlerts: [RiskAlert]
    public var reports: [RollingReport]
    public var sourceFailures: [SourceFailure]
    public var productInformationBaseline: [String: String]
    public var communityBaseline: [String: String]
    public var marketplaceBaseline: [String: String]
    public var settings: AppSettings
    public var lastRunAt: Date?
    public var lastSuccessfulRunAt: Date?

    public init(
        schemaVersion: Int = 1,
        products: [TrackedProduct],
        updates: [ProductUpdate] = [],
        communityDiscussions: [CommunityDiscussion] = [],
        featureSpeculations: [FeatureSpeculation] = [],
        listings: [MarketplaceListing] = [],
        priceBaselines: [PriceBaseline] = [],
        sellerConversations: [SellerConversation] = [],
        verifiedOpportunities: [VerifiedOpportunity] = [],
        riskAlerts: [RiskAlert] = [],
        reports: [RollingReport] = [],
        sourceFailures: [SourceFailure] = [],
        productInformationBaseline: [String: String] = [:],
        communityBaseline: [String: String] = [:],
        marketplaceBaseline: [String: String] = [:],
        settings: AppSettings = AppSettings(),
        lastRunAt: Date? = nil,
        lastSuccessfulRunAt: Date? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.products = products
        self.updates = updates
        self.communityDiscussions = communityDiscussions
        self.featureSpeculations = featureSpeculations
        self.listings = listings
        self.priceBaselines = priceBaselines
        self.sellerConversations = sellerConversations
        self.verifiedOpportunities = verifiedOpportunities
        self.riskAlerts = riskAlerts
        self.reports = reports
        self.sourceFailures = sourceFailures
        self.productInformationBaseline = productInformationBaseline
        self.communityBaseline = communityBaseline
        self.marketplaceBaseline = marketplaceBaseline
        self.settings = settings
        self.lastRunAt = lastRunAt
        self.lastSuccessfulRunAt = lastSuccessfulRunAt
    }
}

public struct IngestionBatch: Codable, Sendable {
    public var updates: [ProductUpdate]
    public var communityDiscussions: [CommunityDiscussion]
    public var featureSpeculations: [FeatureSpeculation]
    public var listings: [MarketplaceListing]
    public var sellerConversations: [SellerConversation]
    public var sourceFailures: [SourceFailure]
    public var sourceSuccesses: [String]?

    public init(
        updates: [ProductUpdate] = [],
        communityDiscussions: [CommunityDiscussion] = [],
        featureSpeculations: [FeatureSpeculation] = [],
        listings: [MarketplaceListing] = [],
        sellerConversations: [SellerConversation] = [],
        sourceFailures: [SourceFailure] = [],
        sourceSuccesses: [String]? = nil
    ) {
        self.updates = updates
        self.communityDiscussions = communityDiscussions
        self.featureSpeculations = featureSpeculations
        self.listings = listings
        self.sellerConversations = sellerConversations
        self.sourceFailures = sourceFailures
        self.sourceSuccesses = sourceSuccesses
    }
}

public enum StableFingerprint {
    public static func make(_ parts: [String]) -> String {
        let text = parts.joined(separator: "\u{001f}")
        return make(Data(text.utf8))
    }

    public static func make(_ data: Data) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}

extension String {
    var normalizedForFingerprint: String {
        lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
