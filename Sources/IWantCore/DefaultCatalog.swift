import Foundation

public enum DefaultCatalog {
    private static let seedDate = Date(timeIntervalSince1970: 1_735_689_600)

    public static func makeState() -> MonitoringState {
        MonitoringState(
            products: products,
            priceBaselines: [macProCompletedBaseline]
        )
    }

    public static let products: [TrackedProduct] = [
        TrackedProduct(
            id: "xiaomi-smart-storage",
            name: "小米智能存储/小米 NAS",
            category: .upcoming,
            marketplaceEnabled: true,
            aliases: [
                alias("xiaomi-nas", "小米 NAS"),
                alias("xiaomi-storage", "小米智能存储")
            ],
            variants: [
                variant("retail", "量产零售版", .marketplace),
                variant("test", "测试版", .marketplace),
                variant("engineering", "工程机", .marketplace),
                variant("media", "媒体机", .marketplace)
            ],
            separationRules: ["版本、容量和硬盘组合分别统计；单独硬盘不计入整机样本"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "xiaomi-skynomad",
            name: "小米原厂升顶帐篷露营车型",
            category: .upcoming,
            marketplaceEnabled: false,
            aliases: [
                alias("skynomad", "SkyNomad"),
                alias("pengcheng", "小米澎程"),
                alias("xuntian", "小米寻天", different: true),
                alias("kunlun", "昆仑", different: true),
                alias("n90", "N90", different: true),
                alias("n9", "N9", different: true),
                alias("yu9", "YU9", different: true)
            ],
            variants: [variant("unknown", "未定正式车型", .unannounced)],
            separationRules: ["检索别名不得默认属于同一项目", "车辆默认不进入闲鱼统计"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "vala-kcar",
            name: "VALA Kcar 最小露营车",
            category: .upcoming,
            marketplaceEnabled: false,
            aliases: [alias("vala-kcar-alias", "Kcar")],
            variants: [variant("kcar", "Kcar", .unannounced)],
            separationRules: ["不得使用 VALA Home 或 VALA Pro 信息替代 Kcar"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "starlink-mini",
            name: "Starlink Mini",
            category: .released,
            marketplaceEnabled: true,
            aliases: [
                alias("starlink-next-mini", "下一代 Mini", different: true),
                alias("mini-rugged", "Mini Rugged", different: true),
                alias("mini-battery", "内置电池版本", different: true)
            ],
            variants: [
                variant("current", "当前 Mini 用户终端", .marketplace),
                variant("next", "下一代 Mini", .unannounced),
                variant("rugged", "Mini Rugged", .unannounced),
                variant("battery", "内置电池版本", .unannounced)
            ],
            separationRules: ["不得把 Starlink 卫星型号识别为用户终端"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "apple-foldable",
            name: "苹果折叠手机",
            category: .upcoming,
            marketplaceEnabled: false,
            aliases: [],
            variants: [variant("unconfirmed", "未确认正式名称", .unannounced)],
            separationRules: ["未获苹果官方确认的名称、价格和规格一律标记为传闻"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "huawei-trifold",
            name: "华为三折叠手机产品族",
            category: .released,
            marketplaceEnabled: true,
            aliases: [],
            variants: [
                variant("mate-xt", "Mate XT", .marketplace),
                variant("mate-xts", "Mate XTs", .marketplace),
                variant("next-generation", "下一代三折叠", .unannounced)
            ],
            separationRules: ["Mate XT、Mate XTs 与下一代三折叠分别维护，禁止混用规格和二手价格"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "pixel-stand-2",
            name: "Google Pixel Stand 2",
            category: .discontinued,
            marketplaceEnabled: true,
            aliases: [],
            variants: [
                variant("dock-only", "仅底座", .marketplace),
                variant("complete-kit", "完整电源套装", .marketplace)
            ],
            separationRules: ["与第一代、仿品和兼容底座分开"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "meta-rayban-display",
            name: "Meta Ray-Ban Display",
            category: .released,
            marketplaceEnabled: true,
            aliases: [],
            variants: [variant("complete-set", "完整套装", .marketplace)],
            separationRules: [
                "与普通无显示屏 Ray-Ban Meta、Oakley Meta 和 Orion 原型分开",
                "完整套装包含眼镜、匹配的 Neural Band、充电盒和必要配件"
            ],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "apple-studio-display-xdr-2026",
            name: "Apple Studio Display XDR（2026款27英寸）",
            category: .released,
            marketplaceEnabled: true,
            aliases: [],
            variants: [
                variant("standard-adjustable", "标准玻璃+可调支架", .marketplace),
                variant("nano-adjustable", "Nano-texture+可调支架", .marketplace),
                variant("standard-vesa", "标准玻璃+VESA", .marketplace),
                variant("nano-vesa", "Nano-texture+VESA", .marketplace)
            ],
            separationRules: ["不同玻璃、支架和 VESA 版本分别统计", "不得与普通 Studio Display 混算"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "apple-pro-display-xdr",
            name: "Apple Pro Display XDR（旧款32英寸6K）",
            category: .discontinued,
            marketplaceEnabled: true,
            aliases: [],
            variants: [
                variant("standard-display", "标准玻璃仅显示器", .marketplace),
                variant("standard-stand", "标准玻璃+Pro Stand", .marketplace),
                variant("nano-display", "Nano-texture仅显示器", .marketplace),
                variant("nano-stand", "Nano-texture+Pro Stand", .marketplace),
                variant("vesa", "VESA 版本", .marketplace)
            ],
            separationRules: ["玻璃类型及是否含 Pro Stand/VESA 分组统计"],
            createdAt: seedDate,
            updatedAt: seedDate
        ),
        TrackedProduct(
            id: "mac-pro-2013",
            name: "Apple Mac Pro 2013 圆筒版高配",
            category: .discontinued,
            marketplaceEnabled: true,
            aliases: [
                alias("trashcan", "垃圾桶 Mac Pro"),
                alias("cylinder", "圆筒 Mac Pro")
            ],
            variants: [
                ProductVariant(
                    id: "12c-d700",
                    name: "12核/双D700高配",
                    priceStatus: .marketplace,
                    primaryMarketplaceGroupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original"
                )
            ],
            separationRules: [
                "原厂配置与后升级机分开",
                "D300、D500 和低核心版本不得混入"
            ],
            firstBaselinePending: false,
            createdAt: seedDate,
            updatedAt: seedDate
        )
    ]

    public static let macProCompletedBaseline = PriceBaseline(
        id: "baseline-mac-pro-2013-12c-d700-initial",
        productID: "mac-pro-2013",
        variantID: "12c-d700",
        groupKey: "12c-e5-2697v2-64gb-1tb-dual-d700-original",
        groupLabel: "12核 E5-2697 v2、64GB、1TB、双D700整机",
        windowStart: Date(timeIntervalSince1970: 1_734_480_000),
        windowEnd: Date(timeIntervalSince1970: 1_735_689_600),
        capturedAt: seedDate,
        validSampleCount: 5,
        averageListingPriceCNY: Decimal(3926),
        medianListingPriceCNY: Decimal(4050),
        p25ListingPriceCNY: Decimal(3980),
        p75ListingPriceCNY: Decimal(4200),
        reliability: .limited,
        initialBaselineCompleted: true
    )

    private static func alias(_ id: String, _ value: String, different: Bool = false) -> ProductAlias {
        ProductAlias(id: id, value: value, mayBeDifferentProject: different)
    }

    private static func variant(_ id: String, _ name: String, _ status: PriceStatus) -> ProductVariant {
        ProductVariant(id: id, name: name, priceStatus: status)
    }
}
