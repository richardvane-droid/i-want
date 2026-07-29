import Foundation

public struct ValidationIssue: Codable, Hashable, Sendable {
    public enum Severity: String, Codable, Sendable {
        case error
        case warning
    }

    public var severity: Severity
    public var path: String
    public var message: String
}

public enum StateValidator {
    public static func validate(_ state: MonitoringState) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        let productIDs = state.products.map(\.id)
        for duplicate in duplicates(productIDs) {
            issues.append(.init(severity: .error, path: "products", message: "重复产品ID：\(duplicate)"))
        }
        for product in state.products {
            if product.variants.isEmpty {
                issues.append(.init(
                    severity: .error,
                    path: "products.\(product.id).variants",
                    message: "产品至少需要一个独立价格型号"
                ))
            }
            for duplicate in duplicates(product.variants.map(\.id)) {
                issues.append(.init(
                    severity: .error,
                    path: "products.\(product.id).variants",
                    message: "重复型号ID：\(duplicate)"
                ))
            }
        }
        let known = Set(productIDs)
        for update in state.updates where !known.contains(update.productID) {
            issues.append(.init(
                severity: .error,
                path: "updates.\(update.id)",
                message: "引用未知产品 \(update.productID)"
            ))
        }
        for listing in state.listings where !known.contains(listing.productID) {
            issues.append(.init(
                severity: .error,
                path: "listings.\(listing.id)",
                message: "引用未知产品 \(listing.productID)"
            ))
        }
        for evidence in state.updates.flatMap(\.evidence) where evidence.kind == .searchSnippet {
            issues.append(.init(
                severity: .warning,
                path: "evidence.\(evidence.id)",
                message: "搜索摘要不能作为正式证据"
            ))
        }
        if state.settings.suspendedSourceModules.contains("xiaomi-new-product-calendar") == false
            || state.settings.suspendedSourceModules.contains("sams-club-new-product-calendar") == false {
            issues.append(.init(
                severity: .warning,
                path: "settings.suspendedSourceModules",
                message: "当前要求暂停的新品日历模块被启用"
            ))
        }
        return issues
    }

    private static func duplicates(_ values: [String]) -> [String] {
        Dictionary(grouping: values, by: { $0 })
            .filter { $0.value.count > 1 }
            .map(\.key)
            .sorted()
    }
}
