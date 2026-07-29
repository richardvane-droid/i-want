import Foundation

public enum LowPriceBand: String, Codable, Sendable {
    case slightlyBelow
    case worthWatching
    case potentialOpportunity
    case anomalouslyLow

    public var displayName: String {
        switch self {
        case .slightlyBelow: "略低于均价"
        case .worthWatching: "值得关注"
        case .potentialOpportunity: "潜在机会，需重点验货"
        case .anomalouslyLow: "异常低价或高风险"
        }
    }
}

public struct LowPriceAssessment: Sendable {
    public var deviation: Decimal
    public var band: LowPriceBand
}

public enum MarketplaceStatistics {
    public static func baselines(
        listings: [MarketplaceListing],
        now: Date,
        calendar: Calendar = beijingCalendar
    ) -> [PriceBaseline] {
        let dayStart = calendar.startOfDay(for: now)
        guard let windowStart = calendar.date(byAdding: .day, value: -13, to: dayStart),
              let windowEnd = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: dayStart)
        else { return [] }

        let windowed = listings.filter { listing in
            let date = listing.sourcePublishedAt ?? listing.firstObservedAt
            return listing.isValidPriceSample && date >= windowStart && date <= windowEnd
        }
        let deduplicated = Dictionary(
            windowed
                .sorted(by: { $0.lastObservedAt < $1.lastObservedAt })
                .map { ($0.crossDayDeduplicationKey, $0) },
            uniquingKeysWith: { _, newest in newest }
        ).values

        let groups = Dictionary(grouping: deduplicated) {
            "\($0.productID)|\($0.variantID)|\($0.groupKey)"
        }

        return groups.values.compactMap { group in
            guard let first = group.first else { return nil }
            let prices = group.map(\.priceCNY).sorted()
            let count = prices.count
            let reliability = SampleReliability.from(count: count)
            let average: Decimal? = count >= 5
                ? rounded(prices.reduce(0, +) / Decimal(count))
                : nil
            return PriceBaseline(
                id: "baseline-\(first.productID)-\(first.variantID)-\(first.groupKey)-\(dayKey(now, calendar: calendar))",
                productID: first.productID,
                variantID: first.variantID,
                groupKey: first.groupKey,
                groupLabel: first.groupLabel,
                windowStart: windowStart,
                windowEnd: windowEnd,
                capturedAt: now,
                validSampleCount: count,
                averageListingPriceCNY: average,
                medianListingPriceCNY: quantile(prices, percentile: Decimal(string: "0.5")!),
                p25ListingPriceCNY: quantile(prices, percentile: Decimal(string: "0.25")!),
                p75ListingPriceCNY: quantile(prices, percentile: Decimal(string: "0.75")!),
                reliability: reliability,
                initialBaselineCompleted: true
            )
        }
        .sorted { $0.id < $1.id }
    }

    public static func assess(
        listingPrice: Decimal,
        against baseline: PriceBaseline
    ) -> LowPriceAssessment? {
        guard let average = baseline.averageListingPriceCNY, average > 0, listingPrice < average else {
            return nil
        }
        let deviation = (average - listingPrice) / average
        let band: LowPriceBand
        if deviation < Decimal(string: "0.10")! {
            band = .slightlyBelow
        } else if deviation < Decimal(string: "0.20")! {
            band = .worthWatching
        } else if deviation < Decimal(string: "0.35")! {
            band = .potentialOpportunity
        } else {
            band = .anomalouslyLow
        }
        return LowPriceAssessment(deviation: deviation, band: band)
    }

    public static let beijingCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    private static func quantile(_ sorted: [Decimal], percentile: Decimal) -> Decimal? {
        guard !sorted.isEmpty else { return nil }
        guard sorted.count > 1 else { return sorted[0] }
        let position = percentile * Decimal(sorted.count - 1)
        let number = NSDecimalNumber(decimal: position)
        let lower = number.intValue
        let upper = min(lower + 1, sorted.count - 1)
        let fraction = position - Decimal(lower)
        return rounded(sorted[lower] + ((sorted[upper] - sorted[lower]) * fraction))
    }

    private static func rounded(_ value: Decimal) -> Decimal {
        var source = value
        var result = Decimal()
        NSDecimalRound(&result, &source, 0, .plain)
        return result
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

public enum ListingCleaner {
    private static let excludedTerms = [
        "求购", "回收", "租赁", "出租", "订金", "定金", "代找", "交换",
        "教程", "维修服务", "空盒", "仅包装", "单独硬盘", "链接勿拍"
    ]

    public static func normalize(_ listing: MarketplaceListing) -> MarketplaceListing {
        var result = listing
        let combined = "\(listing.title) \(listing.description)".lowercased()
        if excludedTerms.contains(where: combined.contains) {
            result.isExcludedCategory = true
        }
        if listing.priceCNY <= 1 {
            result.isExcludedCategory = true
        }
        return result
    }
}
