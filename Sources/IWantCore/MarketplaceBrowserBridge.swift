import Foundation

public struct MarketplaceSearchLink: Hashable, Identifiable, Sendable {
    public var id: String
    public var productID: String
    public var variantID: String
    public var title: String
    public var query: String
    public var url: URL
}

public enum MarketplaceBrowserBridge {
    public static let policyNotice =
        "闲鱼未提供本项目可用的公开授权检索或会话 API；浏览器助手只操作官方网页。登录、验证码、协议确认和最终发送必须由用户本人完成。"

    public static func searchLinks(for product: TrackedProduct) -> [MarketplaceSearchLink] {
        guard product.marketplaceEnabled else { return [] }
        return product.variants
            .filter { $0.priceStatus == .marketplace }
            .compactMap { variant in
                let query = searchQuery(product: product, variant: variant)
                guard let url = searchURL(query: query) else { return nil }
                return MarketplaceSearchLink(
                    id: "\(product.id)|\(variant.id)",
                    productID: product.id,
                    variantID: variant.id,
                    title: variant.name,
                    query: query,
                    url: url
                )
            }
    }

    public static func searchURL(query: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.goofish.com"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url
    }

    private static func searchQuery(
        product: TrackedProduct,
        variant: ProductVariant
    ) -> String {
        let variantIsGeneric = ["默认型号", "完整套装"].contains(variant.name)
        if variantIsGeneric {
            return product.name
        }
        return "\(product.name) \(variant.name)"
    }
}

public extension SellerContactPolicy {
    static func initialQuestion(for listing: MarketplaceListing) -> String {
        """
        你好，想核对这件商品：
        1. 准确型号、容量/配置和出售范围是什么？
        2. 页面 ¥\(PriceFieldRenderer.integer(listing.priceCNY)) 是否为闲鱼可直接下单的整机价格？
        3. 激活、通电、维修或拆修历史如何？
        4. 附件、发票、保修凭证和账号解绑情况如何？
        5. 是否支持闲鱼担保、验货宝或当面测试？
        """
    }

    static func followUpQuestion(for listing: MarketplaceListing) -> String {
        """
        你好，再补充确认一下这件 ¥\(PriceFieldRenderer.integer(listing.priceCNY)) 的商品：
        1. 页面价格是否确定为准确型号/配置对应的整机价格？
        2. 是否有激活、维修、拆修或账号未解绑情况？
        3. 是否支持闲鱼担保、验货宝或当面完整测试？
        """
    }
}
