import Foundation

public struct TrackedProductInput: Equatable, Sendable {
    public var name: String
    public var category: ProductCategory
    public var enabled: Bool
    public var marketplaceEnabled: Bool
    public var aliases: [String]
    public var variants: [String]
    public var separationRules: [String]

    public init(
        name: String,
        category: ProductCategory = .upcoming,
        enabled: Bool = true,
        marketplaceEnabled: Bool = false,
        aliases: [String] = [],
        variants: [String] = ["默认型号"],
        separationRules: [String] = []
    ) {
        self.name = name
        self.category = category
        self.enabled = enabled
        self.marketplaceEnabled = marketplaceEnabled
        self.aliases = aliases
        self.variants = variants
        self.separationRules = separationRules
    }

    public init(product: TrackedProduct) {
        self.init(
            name: product.name,
            category: product.category,
            enabled: product.enabled,
            marketplaceEnabled: product.marketplaceEnabled,
            aliases: product.aliases.map(\.value),
            variants: product.variants.map(\.name),
            separationRules: product.separationRules
        )
    }
}

public enum WatchlistEditorError: LocalizedError {
    case emptyName
    case productNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            "商品名称不能为空"
        case let .productNotFound(id):
            "找不到商品：\(id)"
        }
    }
}

public enum WatchlistEditor {
    @discardableResult
    public static func add(
        _ rawInput: TrackedProductInput,
        preferredID: String? = nil,
        to state: inout MonitoringState,
        now: Date = Date()
    ) throws -> TrackedProduct {
        let input = try normalized(rawInput)
        let baseID = stableIdentifier(for: preferredID ?? input.name)
        let id = availableIdentifier(baseID, excluding: nil, in: state.products)
        let priceStatus: PriceStatus = input.marketplaceEnabled
            ? .marketplace
            : defaultPriceStatus(for: input.category)
        let product = TrackedProduct(
            id: id,
            name: input.name,
            category: input.category,
            enabled: input.enabled,
            marketplaceEnabled: input.marketplaceEnabled,
            aliases: makeAliases(input.aliases),
            variants: makeVariants(input.variants, priceStatus: priceStatus),
            separationRules: input.separationRules,
            firstBaselinePending: input.marketplaceEnabled,
            createdAt: now,
            updatedAt: now
        )
        state.products.append(product)
        return product
    }

    @discardableResult
    public static func update(
        productID: String,
        with rawInput: TrackedProductInput,
        in state: inout MonitoringState,
        now: Date = Date()
    ) throws -> TrackedProduct {
        guard let index = state.products.firstIndex(where: { $0.id == productID }) else {
            throw WatchlistEditorError.productNotFound(productID)
        }
        let input = try normalized(rawInput)
        let current = state.products[index]
        let aliases = mergeAliases(input.aliases, preserving: current.aliases)
        let variants = mergeVariants(
            input.variants,
            preserving: current.variants,
            fallbackPriceStatus: input.marketplaceEnabled
                ? .marketplace
                : defaultPriceStatus(for: input.category)
        )
        let marketplaceWasEnabled = current.marketplaceEnabled

        var updated = current
        updated.name = input.name
        updated.category = input.category
        updated.enabled = input.enabled
        updated.marketplaceEnabled = input.marketplaceEnabled
        updated.aliases = aliases
        updated.variants = variants
        updated.separationRules = input.separationRules
        updated.firstBaselinePending = input.marketplaceEnabled
            && (!marketplaceWasEnabled || current.firstBaselinePending)
        updated.updatedAt = now
        state.products[index] = updated
        return updated
    }

    public static func delete(
        productID: String,
        from state: inout MonitoringState
    ) throws {
        guard state.products.contains(where: { $0.id == productID }) else {
            throw WatchlistEditorError.productNotFound(productID)
        }

        let listingIDs = Set(
            state.listings
                .filter { $0.productID == productID }
                .map(\.id)
        )
        state.products.removeAll { $0.id == productID }
        state.updates.removeAll { $0.productID == productID }
        state.communityDiscussions.removeAll { $0.productID == productID }
        state.featureSpeculations.removeAll { $0.productID == productID }
        state.listings.removeAll { $0.productID == productID }
        state.priceBaselines.removeAll { $0.productID == productID }
        state.sellerConversations.removeAll { listingIDs.contains($0.listingID) }
        state.verifiedOpportunities.removeAll { $0.productID == productID }
        state.riskAlerts.removeAll { $0.productID == productID }
        state.productInformationBaseline = removingKeys(
            prefixedBy: "\(productID)|",
            from: state.productInformationBaseline
        )
        state.communityBaseline = removingKeys(
            prefixedBy: "\(productID)|",
            from: state.communityBaseline
        )
        state.marketplaceBaseline = removingKeys(
            prefixedBy: "\(productID)|",
            from: state.marketplaceBaseline
        )
    }

    private static func normalized(
        _ input: TrackedProductInput
    ) throws -> TrackedProductInput {
        let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw WatchlistEditorError.emptyName }
        return TrackedProductInput(
            name: name,
            category: input.category,
            enabled: input.enabled,
            marketplaceEnabled: input.marketplaceEnabled,
            aliases: uniqueNonempty(input.aliases),
            variants: uniqueNonempty(input.variants).isEmpty
                ? ["默认型号"]
                : uniqueNonempty(input.variants),
            separationRules: uniqueNonempty(input.separationRules)
        )
    }

    private static func makeAliases(_ values: [String]) -> [ProductAlias] {
        var usedIDs: Set<String> = []
        return values.map { value in
            ProductAlias(
                id: uniqueComponentIdentifier(
                    stableIdentifier(for: value),
                    used: &usedIDs
                ),
                value: value
            )
        }
    }

    private static func mergeAliases(
        _ values: [String],
        preserving existing: [ProductAlias]
    ) -> [ProductAlias] {
        let existingByValue = Dictionary(
            existing.map { (normalizedComparison($0.value), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let preservedIDs = values.compactMap {
            existingByValue[normalizedComparison($0)]?.id
        }
        var usedIDs = Set(preservedIDs)
        return values.map { value in
            if let preserved = existingByValue[normalizedComparison(value)] {
                return preserved
            }
            return ProductAlias(
                id: uniqueComponentIdentifier(
                    stableIdentifier(for: value),
                    used: &usedIDs
                ),
                value: value
            )
        }
    }

    private static func makeVariants(
        _ values: [String],
        priceStatus: PriceStatus
    ) -> [ProductVariant] {
        var usedIDs: Set<String> = []
        return values.map { value in
            ProductVariant(
                id: uniqueComponentIdentifier(
                    stableIdentifier(for: value),
                    used: &usedIDs
                ),
                name: value,
                priceStatus: priceStatus
            )
        }
    }

    private static func mergeVariants(
        _ values: [String],
        preserving existing: [ProductVariant],
        fallbackPriceStatus: PriceStatus
    ) -> [ProductVariant] {
        let existingByName = Dictionary(
            existing.map { (normalizedComparison($0.name), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let preservedIDs = values.compactMap {
            existingByName[normalizedComparison($0)]?.id
        }
        var usedIDs = Set(preservedIDs)
        return values.map { value in
            if let preserved = existingByName[normalizedComparison(value)] {
                return preserved
            }
            return ProductVariant(
                id: uniqueComponentIdentifier(
                    stableIdentifier(for: value),
                    used: &usedIDs
                ),
                name: value,
                priceStatus: fallbackPriceStatus
            )
        }
    }

    private static func defaultPriceStatus(
        for category: ProductCategory
    ) -> PriceStatus {
        switch category {
        case .upcoming:
            .unannounced
        case .released:
            .officialOnSale
        case .discontinued:
            .discontinuedNoMarketplace
        }
    }

    private static func stableIdentifier(for rawValue: String) -> String {
        let latin = rawValue.applyingTransform(.toLatin, reverse: false) ?? rawValue
        let folded = latin.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let scalars = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar)
                ? Character(String(scalar))
                : "-"
        }
        let components = String(scalars)
            .split(separator: "-", omittingEmptySubsequences: true)
            .map(String.init)
        let identifier = components.joined(separator: "-").lowercased()
        return identifier.isEmpty ? "product" : String(identifier.prefix(64))
    }

    private static func availableIdentifier(
        _ rawBase: String,
        excluding excludedID: String?,
        in products: [TrackedProduct]
    ) -> String {
        let base = rawBase.isEmpty ? "product" : rawBase
        let used = Set(products.compactMap { product in
            product.id == excludedID ? nil : product.id
        })
        guard used.contains(base) else { return base }
        var suffix = 2
        while used.contains("\(base)-\(suffix)") {
            suffix += 1
        }
        return "\(base)-\(suffix)"
    }

    private static func uniqueComponentIdentifier(
        _ base: String,
        used: inout Set<String>
    ) -> String {
        if used.insert(base).inserted {
            return base
        }
        var suffix = 2
        while !used.insert("\(base)-\(suffix)").inserted {
            suffix += 1
        }
        return "\(base)-\(suffix)"
    }

    private static func uniqueNonempty(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.compactMap { rawValue in
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = normalizedComparison(value)
            guard !value.isEmpty, seen.insert(key).inserted else { return nil }
            return value
        }
    }

    private static func normalizedComparison(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "zh_CN")
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removingKeys(
        prefixedBy prefix: String,
        from values: [String: String]
    ) -> [String: String] {
        values.filter { !$0.key.hasPrefix(prefix) }
    }
}

public struct ProductLocation: Identifiable, Sendable {
    public var id: String { product.id }
    public var product: TrackedProduct
    public var confidence: Double
    public var matchReason: String

    public init(
        product: TrackedProduct,
        confidence: Double,
        matchReason: String
    ) {
        self.product = product
        self.confidence = confidence
        self.matchReason = matchReason
    }
}

public enum ProductLocator {
    public static func locate(
        _ description: String,
        in products: [TrackedProduct],
        limit: Int = 5
    ) -> [ProductLocation] {
        let query = searchableText(description)
        guard !query.isEmpty else { return [] }
        let deduplicated = Dictionary(
            products.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return deduplicated.values.compactMap { product in
            location(for: product, query: query)
        }
        .filter { $0.confidence >= 0.18 }
        .sorted {
            if $0.confidence == $1.confidence {
                return $0.product.name.localizedStandardCompare($1.product.name) == .orderedAscending
            }
            return $0.confidence > $1.confidence
        }
        .prefix(max(0, limit))
        .map { $0 }
    }

    public static func inferredInput(
        from description: String
    ) -> TrackedProductInput {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let inferredName = displayName(from: trimmed)
        let normalized = searchableText(trimmed)
        let discontinuedTerms = ["停产", "绝版", "旧款", "老款", "discontinued", "vintage"]
        let upcomingTerms = ["未发布", "还没出", "即将", "传闻", "概念", "upcoming", "rumor"]
        let marketplaceTerms = ["二手", "闲鱼", "中古", "挂牌", "used", "secondhand"]
        let category: ProductCategory
        if discontinuedTerms.contains(where: { normalized.contains(searchableText($0)) }) {
            category = .discontinued
        } else if upcomingTerms.contains(where: { normalized.contains(searchableText($0)) }) {
            category = .upcoming
        } else {
            category = .released
        }
        return TrackedProductInput(
            name: inferredName,
            category: category,
            marketplaceEnabled: marketplaceTerms.contains {
                normalized.contains(searchableText($0))
            }
        )
    }

    private struct SearchCandidate {
        var value: String
        var reason: String
    }

    private static func location(
        for product: TrackedProduct,
        query: String
    ) -> ProductLocation? {
        let safeAliases = product.aliases.filter { !$0.mayBeDifferentProject }
        let unsafeAliases = product.aliases.filter(\.mayBeDifferentProject)
        let canonicalCandidates = [
            SearchCandidate(value: product.name, reason: "名称")
        ] + safeAliases.map {
            SearchCandidate(value: $0.value, reason: "别名“\($0.value)”")
        } + product.variants.map {
            SearchCandidate(value: $0.name, reason: "型号“\($0.name)”")
        }

        let containsUnsafeAlias = unsafeAliases.contains {
            let value = compact(searchableText($0.value))
            return value.count >= 2 && compact(query).contains(value)
        }
        let containsCanonicalTerm = canonicalCandidates.contains {
            let value = compact(searchableText($0.value))
            return value.count >= 3 && compact(query).contains(value)
        }
        if containsUnsafeAlias && !containsCanonicalTerm {
            return nil
        }

        var candidates = canonicalCandidates
        if let hints = semanticHints[product.id] {
            candidates.append(SearchCandidate(
                value: hints.joined(separator: " "),
                reason: "常见描述"
            ))
        }
        candidates.append(SearchCandidate(
            value: product.separationRules.joined(separator: " "),
            reason: "规格描述"
        ))

        let queryFeatures = features(query)
        guard !queryFeatures.isEmpty else { return nil }
        var bestScore = 0.0
        var bestReason = "名称"
        for candidate in candidates where !candidate.value.isEmpty {
            let candidateText = searchableText(candidate.value)
            let candidateCompact = compact(candidateText)
            let queryCompact = compact(query)
            var score = similarity(
                queryFeatures: queryFeatures,
                candidateFeatures: features(candidateText)
            )
            if candidateCompact.count >= 3 && queryCompact.contains(candidateCompact) {
                score = max(score, candidate.reason == "名称" ? 1.0 : 0.96)
            }
            if queryCompact.count >= 4
                && candidateCompact.contains(queryCompact)
                && candidate.reason != "常见描述" {
                score = max(score, 0.88)
            }
            if score > bestScore {
                bestScore = score
                bestReason = candidate.reason
            }
        }
        guard bestScore > 0 else { return nil }
        return ProductLocation(
            product: product,
            confidence: min(bestScore, 1),
            matchReason: bestReason
        )
    }

    private static func similarity(
        queryFeatures: Set<String>,
        candidateFeatures: Set<String>
    ) -> Double {
        guard !candidateFeatures.isEmpty else { return 0 }
        let overlap = Double(queryFeatures.intersection(candidateFeatures).count)
        guard overlap > 0 else { return 0 }
        let coverage = overlap / Double(queryFeatures.count)
        let dice = (2 * overlap)
            / Double(queryFeatures.count + candidateFeatures.count)
        return 0.72 * coverage + 0.28 * dice
    }

    private static func features(_ text: String) -> Set<String> {
        let normalized = searchableText(text)
        var result: Set<String> = []
        let words = normalized.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        for word in words where !latinStopWords.contains(word) {
            let value = compact(word)
            if value.count >= 2 {
                result.insert(value)
            }
        }

        let cjk = Array(normalized.unicodeScalars.filter(isCJK))
        for scalar in cjk {
            result.insert(String(scalar))
        }
        if cjk.count >= 2 {
            for index in 0..<(cjk.count - 1) {
                let first = String(cjk[index])
                let second = String(cjk[index + 1])
                let bigram = first + second
                result.insert(bigram)
            }
        }
        return result
    }

    private static func displayName(from description: String) -> String {
        var result = description
        for phrase in displayIntentPhrases {
            result = result.replacingOccurrences(
                of: phrase,
                with: "",
                options: [.caseInsensitive, .diacriticInsensitive]
            )
        }
        result = result.trimmingCharacters(
            in: .whitespacesAndNewlines.union(.punctuationCharacters)
        )
        if result.isEmpty {
            return description.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(result.prefix(80))
    }

    private static func searchableText(_ rawValue: String) -> String {
        var value = rawValue.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "zh_CN")
        )
        for phrase in searchIntentPhrases {
            value = value.replacingOccurrences(of: phrase, with: " ")
        }
        let scalars = value.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar)
                ? Character(String(scalar))
                : " "
        }
        return String(scalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func compact(_ value: String) -> String {
        value.filter { !$0.isWhitespace }
    }

    private static func isCJK(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF:
            true
        default:
            false
        }
    }

    private static let latinStopWords: Set<String> = [
        "a", "an", "find", "for", "i", "looking", "please", "product",
        "the", "track", "want"
    ]

    private static let searchIntentPhrases = [
        "我想要", "我想", "想要", "帮我找", "帮忙找", "用来", "可以",
        "追踪", "跟踪", "关注", "定位", "商品", "产品", "大概", "一下",
        "一个", "那个", "那台", "这款", "的"
    ]

    private static let displayIntentPhrases = [
        "我想要", "我想", "想要", "帮我找", "帮忙找", "请帮我",
        "追踪", "跟踪", "关注一下", "关注", "定位一下", "定位"
    ]

    private static let semanticHints: [String: [String]] = [
        "xiaomi-smart-storage": [
            "小米 NAS 网络存储 私有云 智能存储 家庭存储"
        ],
        "xiaomi-skynomad": [
            "小米 SkyNomad 澎程 原厂 升顶帐篷 露营车 房车"
        ],
        "vala-kcar": [
            "VALA Kcar 纯电 小型 最小 露营车 房车"
        ],
        "starlink-mini": [
            "Starlink Mini 星链 便携 卫星上网 用户终端"
        ],
        "apple-foldable": [
            "Apple 苹果 折叠 iPhone 折叠手机"
        ],
        "huawei-trifold": [
            "Huawei 华为 三折叠 手机 Mate XT Mate XTs"
        ],
        "pixel-stand-2": [
            "Google 谷歌 Pixel Stand 2 第二代 无线充电 充电底座"
        ],
        "meta-rayban-display": [
            "Meta Ray-Ban 雷朋 带显示屏 智能眼镜 Neural Band"
        ],
        "apple-studio-display-xdr-2026": [
            "Apple 苹果 Studio Display XDR 2026 27英寸 显示器"
        ],
        "apple-pro-display-xdr": [
            "Apple 苹果 Pro Display XDR 旧款 32英寸 6K 显示器"
        ],
        "mac-pro-2013": [
            "Apple 苹果 Mac Pro 2013 圆筒 垃圾桶 台式电脑 12核 双D700 高配"
        ]
    ]
}
