import Foundation

public enum ManualMarketplaceError: LocalizedError {
    case invalidListingURL
    case invalidPrice
    case emptyTitle
    case variantNotFound
    case emptyReply
    case initialContactLimitReached
    case conversationNotFound
    case followUpTooSoon
    case followUpAlreadyRecorded
    case initialContactAlreadyRecorded

    public var errorDescription: String? {
        switch self {
        case .invalidListingURL:
            "只接受 https://goofish.com 或其子域名的闲鱼商品链接"
        case .invalidPrice:
            "请输入大于 1 元的有效挂牌价"
        case .emptyTitle:
            "商品标题不能为空"
        case .variantNotFound:
            "找不到所选的二手型号"
        case .emptyReply:
            "卖家回复不能为空"
        case .initialContactLimitReached:
            "过去 24 小时已记录 3 个首次联系，请稍后再核验新卖家"
        case .conversationNotFound:
            "尚未记录该挂牌的首次联系"
        case .followUpTooSoon:
            "首次联系满 24 小时后才能补问"
        case .followUpAlreadyRecorded:
            "该卖家已经补问过一次，不能重复补问"
        case .initialContactAlreadyRecorded:
            "该挂牌已记录首次联系，不能重复发送"
        }
    }
}

public enum ManualMarketplaceService {
    public static func isAllowedListingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else {
            return false
        }
        return host == "goofish.com" || host.hasSuffix(".goofish.com")
    }

    public static func makeListing(
        product: TrackedProduct,
        variantID: String,
        title: String,
        description: String = "",
        priceCNY: Decimal,
        listingURL: URL,
        sellerID: String? = nil,
        isWholeProductPrice: Bool,
        now: Date = Date()
    ) throws -> MarketplaceListing {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            throw ManualMarketplaceError.emptyTitle
        }
        guard priceCNY > 1 else {
            throw ManualMarketplaceError.invalidPrice
        }
        guard isAllowedListingURL(listingURL) else {
            throw ManualMarketplaceError.invalidListingURL
        }
        guard let variant = product.variants.first(where: {
            $0.id == variantID && $0.priceStatus == .marketplace
        }) else {
            throw ManualMarketplaceError.variantNotFound
        }

        let identity = StableFingerprint.make([listingURL.absoluteString])
        let cleanDescription = description
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return MarketplaceListing(
            id: "goofish-\(identity)",
            platform: "xianyu",
            productID: product.id,
            variantID: variant.id,
            sellerID: sellerID?.trimmingCharacters(in: .whitespacesAndNewlines)
                .nilIfEmpty ?? "unknown-\(identity)",
            title: cleanTitle,
            description: cleanDescription.isEmpty ? cleanTitle : cleanDescription,
            listingURL: listingURL,
            priceCNY: priceCNY,
            groupKey: variant.primaryMarketplaceGroupKey
                ?? "\(product.id)-\(variant.id)",
            groupLabel: variant.name,
            condition: .unknown,
            completeness: isWholeProductPrice ? "整机" : "待核验",
            warrantyStatus: "待核验",
            repairStatus: "待核验",
            configurationOrigin: "待核验",
            primaryImageFingerprint: "manual-\(identity)",
            isWholeProductPrice: isWholeProductPrice,
            isExcludedCategory: false,
            isSeverelyIncomplete: false,
            status: .active,
            firstObservedAt: now,
            lastObservedAt: now,
            sourcePublishedAt: now
        )
    }

    public static func recordReply(
        listing: MarketplaceListing,
        existingConversation: SellerConversation?,
        allConversations: [SellerConversation],
        reply: String,
        confirmsExactProduct: Bool,
        confirmsWholeProductPrice: Bool,
        confirmsKeyStatus: Bool,
        supportsPlatformProtection: Bool,
        now: Date = Date()
    ) throws -> SellerConversation {
        let cleanReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanReply.isEmpty else {
            throw ManualMarketplaceError.emptyReply
        }
        if existingConversation == nil,
           !SellerContactPolicy.canMakeInitialContact(
               conversations: allConversations,
               now: now
           ) {
            throw ManualMarketplaceError.initialContactLimitReached
        }

        var conversation = existingConversation ?? SellerConversation(
            id: "conversation-\(listing.id)",
            listingID: listing.id,
            sellerID: listing.sellerID,
            firstContactAt: now.addingTimeInterval(-60),
            messages: [
                SellerMessage(
                    id: "question-\(listing.id)",
                    sentBySeller: false,
                    body: SellerContactPolicy.initialQuestion(for: listing),
                    sentAt: now.addingTimeInterval(-60),
                    ourMessageReadAt: now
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
        conversation.messages.append(SellerMessage(
            id: "reply-\(listing.id)-\(Int(now.timeIntervalSince1970))",
            sentBySeller: true,
            body: cleanReply,
            sentAt: now,
            ourMessageReadAt: now
        ))
        conversation.confirmsExactProduct =
            conversation.confirmsExactProduct || confirmsExactProduct
        conversation.confirmsWholeProductPrice =
            conversation.confirmsWholeProductPrice || confirmsWholeProductPrice
        conversation.confirmsKeyStatus =
            conversation.confirmsKeyStatus || confirmsKeyStatus
        conversation.supportsPlatformProtection =
            conversation.supportsPlatformProtection || supportsPlatformProtection
        return conversation
    }

    public static func recordInitialContact(
        listing: MarketplaceListing,
        existingConversation: SellerConversation?,
        allConversations: [SellerConversation],
        now: Date = Date()
    ) throws -> SellerConversation {
        guard existingConversation == nil else {
            throw ManualMarketplaceError.initialContactAlreadyRecorded
        }
        guard SellerContactPolicy.canMakeInitialContact(
            conversations: allConversations,
            now: now
        ) else {
            throw ManualMarketplaceError.initialContactLimitReached
        }
        return SellerConversation(
            id: "conversation-\(listing.id)",
            listingID: listing.id,
            sellerID: listing.sellerID,
            firstContactAt: now,
            messages: [
                SellerMessage(
                    id: "question-\(listing.id)-\(Int(now.timeIntervalSince1970))",
                    sentBySeller: false,
                    body: SellerContactPolicy.initialQuestion(for: listing),
                    sentAt: now,
                    ourMessageReadAt: nil
                )
            ],
            classification: .noReply,
            classificationReason: "已发送核验问题，等待卖家回复",
            confirmsExactProduct: false,
            confirmsWholeProductPrice: false,
            confirmsKeyStatus: false,
            supportsPlatformProtection: false,
            evidenceAttachmentCount: 0
        )
    }

    public static func recordFollowUp(
        listing: MarketplaceListing,
        conversation: SellerConversation?,
        now: Date = Date()
    ) throws -> SellerConversation {
        guard var conversation else {
            throw ManualMarketplaceError.conversationNotFound
        }
        guard conversation.followUpAt == nil else {
            throw ManualMarketplaceError.followUpAlreadyRecorded
        }
        guard SellerContactPolicy.canFollowUp(conversation, now: now) else {
            throw ManualMarketplaceError.followUpTooSoon
        }
        conversation.followUpAt = now
        conversation.messages.append(SellerMessage(
            id: "follow-up-\(listing.id)-\(Int(now.timeIntervalSince1970))",
            sentBySeller: false,
            body: SellerContactPolicy.followUpQuestion(for: listing),
            sentAt: now,
            ourMessageReadAt: nil
        ))
        return conversation
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
