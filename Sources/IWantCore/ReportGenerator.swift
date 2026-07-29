import Foundation

public enum PriceFieldRenderer {
    public static func render(
        product: TrackedProduct,
        baselines: [PriceBaseline]
    ) -> String {
        let fields = product.variants.map { variant in
            render(variant: variant, product: product, baselines: baselines)
        }
        if fields.count == 1 {
            return fields[0].value
        }
        return fields.map { "\($0.name)：\($0.value)" }.joined(separator: "；")
    }

    private static func render(
        variant: ProductVariant,
        product: TrackedProduct,
        baselines: [PriceBaseline]
    ) -> (name: String, value: String) {
        switch variant.priceStatus {
        case .unannounced:
            return (variant.name, "价格未公布")
        case .announcedNotReleased, .officialOnSale:
            guard let price = variant.officialPrice else {
                return (variant.name, "价格未公布")
            }
            var value = money(price)
            if !variant.mainlandChinaOfficiallyAvailable {
                value += "（中国大陆未官方发售）"
            }
            return (variant.name, value)
        case .discontinuedNoMarketplace:
            return (variant.name, "官方已停售")
        case .marketplace:
            let matching = baselines.filter {
                $0.productID == product.id
                    && $0.variantID == variant.id
                    && (variant.primaryMarketplaceGroupKey == nil
                        || $0.groupKey == variant.primaryMarketplaceGroupKey)
            }
            guard !matching.isEmpty else {
                return (variant.name, "二手价未核验")
            }
            guard let latest = matching
                .filter({ $0.validSampleCount >= 5 && $0.medianListingPriceCNY != nil })
                .max(by: { $0.capturedAt < $1.capturedAt }),
                  let median = latest.medianListingPriceCNY
            else {
                return (variant.name, "二手价样本不足")
            }
            return (
                variant.name,
                "二手中位价¥\(integer(median))（n=\(latest.validSampleCount)）"
            )
        }
    }

    public static func integer(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.groupingSeparator = ""
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    private static func money(_ price: Money) -> String {
        let symbol: String
        switch price.currency.uppercased() {
        case "CNY": symbol = "¥"
        case "USD": symbol = "US$"
        case "EUR": symbol = "€"
        case "GBP": symbol = "£"
        default: symbol = "\(price.currency) "
        }
        return "\(symbol)\(integer(price.amount))（\(price.region)）"
    }
}

public enum ReportGenerator {
    public static func make(
        state: MonitoringState,
        updatesThisRun: [ProductUpdate],
        marketSummaries: [String: String],
        opportunitiesThisRun: [VerifiedOpportunity],
        now: Date
    ) -> RollingReport {
        let products = state.products.filter(\.enabled)
        var lines: [ProductReportLine] = []

        for product in products {
            let price = PriceFieldRenderer.render(product: product, baselines: state.priceBaselines)
            let title = "\(product.name)｜\(price)"
            let updates = updatesThisRun
                .filter { $0.productID == product.id }
                .sorted {
                    if $0.strongestGrade.priority != $1.strongestGrade.priority {
                        return $0.strongestGrade.priority > $1.strongestGrade.priority
                    }
                    return $0.lastObservedAt > $1.lastObservedAt
                }

            if let update = updates.first, let evidence = bestEvidence(update.evidence) {
                let rumor = update.isRumor ? "传闻：" : ""
                let date = dateText(evidence.originalPublishedAt)
                let text = """
                \(title)
                \(rumor)\(update.fact)｜\(evidence.publisher) \(date)｜\(evidence.grade.rawValue)级｜\(update.impact)
                """
                lines.append(ProductReportLine(productID: product.id, text: text, hasUpdate: true))
            } else if let market = marketSummaries[product.id] {
                lines.append(ProductReportLine(
                    productID: product.id,
                    text: "\(title)\n\(market)",
                    hasUpdate: true
                ))
            } else {
                lines.append(ProductReportLine(
                    productID: product.id,
                    text: "\(title)｜无新信息",
                    hasUpdate: false
                ))
            }
        }

        let conclusion: String
        if let opportunity = opportunitiesThisRun.first,
           let product = products.first(where: { $0.id == opportunity.productID }) {
            conclusion = product.name
        } else if let important = updatesThisRun
            .filter({ $0.strongestGrade != .c })
            .sorted(by: { $0.strongestGrade.priority > $1.strongestGrade.priority })
            .first,
                  let product = products.first(where: { $0.id == important.productID }) {
            conclusion = product.name
        } else {
            conclusion = "无合格机会"
        }

        let body = (lines.map(\.text) + ["今日结论｜\(conclusion)"]).joined(separator: "\n")
        return RollingReport(
            id: "report-\(Int(now.timeIntervalSince1970))",
            generatedAt: now,
            productLines: lines,
            conclusion: conclusion,
            body: body,
            updatedProductCount: lines.filter(\.hasUpdate).count,
            verifiedOpportunityCount: opportunitiesThisRun.count
        )
    }

    private static func bestEvidence(_ evidence: [SourceEvidence]) -> SourceEvidence? {
        evidence
            .filter { $0.kind != .searchSnippet }
            .sorted {
                if $0.grade.priority != $1.grade.priority {
                    return $0.grade.priority > $1.grade.priority
                }
                return $0.originalPublishedAt > $1.originalPublishedAt
            }
            .first
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
