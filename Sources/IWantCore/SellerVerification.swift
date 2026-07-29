import Foundation

public enum SellerReplyClassifier {
    private static let automaticPhrases = [
        "亲，商品还在的", "喜欢可以直接拍", "有问题留言", "稍后回复",
        "自动回复", "欢迎光临", "拍下前请联系"
    ]
    private static let concreteTerms = [
        "型号", "容量", "整机", "价格", "激活", "通电", "维修", "拆修",
        "附件", "发票", "保修", "解绑", "验货宝", "担保", "当面", "测试",
        "电池", "序列号", "d700", "12核"
    ]

    public static func classify(_ conversation: SellerConversation) -> (SellerReplyClassification, String) {
        guard let reply = conversation.messages
            .filter(\.sentBySeller)
            .sorted(by: { $0.sentAt < $1.sentAt })
            .last
        else {
            return (.noReply, "尚未收到卖家回复")
        }
        let question = conversation.messages
            .filter { !$0.sentBySeller && $0.sentAt <= reply.sentAt }
            .sorted(by: { $0.sentAt < $1.sentAt })
            .last

        let body = reply.body.lowercased()
        let containsAutomaticPhrase = automaticPhrases.contains { body.contains($0.lowercased()) }
        let answersConcreteQuestion = concreteTerms.contains { body.contains($0.lowercased()) }
        let delay = question.map { reply.sentAt.timeIntervalSince($0.sentAt) }

        if containsAutomaticPhrase && !answersConcreteQuestion {
            return (.automatic, "命中通用自动回复话术，且未回答具体问题")
        }
        if reply.ourMessageReadAt == nil {
            return (.suspectedAutomatic, "我方消息仍显示未读时收到回复")
        }
        if let delay, delay >= 0, delay <= 10, !answersConcreteQuestion {
            return (.suspectedAutomatic, "数秒内回复且未回答具体商品问题")
        }
        if !answersConcreteQuestion {
            return (.suspectedAutomatic, "回复未回答型号、价格或状态等具体问题")
        }
        return (.human, "回复针对具体商品并回答了至少一个核验问题")
    }
}

public enum SellerContactPolicy {
    public static let maximumInitialContactsPerRollingDay = 3
    public static let minimumFollowUpInterval: TimeInterval = 24 * 60 * 60

    public static func canMakeInitialContact(
        conversations: [SellerConversation],
        now: Date
    ) -> Bool {
        let cutoff = now.addingTimeInterval(-24 * 60 * 60)
        return conversations.filter { $0.firstContactAt >= cutoff }.count
            < maximumInitialContactsPerRollingDay
    }

    public static func canFollowUp(_ conversation: SellerConversation, now: Date) -> Bool {
        guard conversation.followUpAt == nil else { return false }
        return now.timeIntervalSince(conversation.firstContactAt) >= minimumFollowUpInterval
    }

    public static let allowedQuestions = [
        "准确型号、容量和出售范围",
        "页面价格是否为闲鱼可直接下单的整机价格",
        "激活、通电和维修历史",
        "附件、发票和保修凭证",
        "账号是否解绑",
        "是否支持闲鱼担保、验货宝或当面测试"
    ]
}

public enum OpportunityEvaluator {
    public static func evaluate(
        listing: MarketplaceListing,
        baseline: PriceBaseline,
        conversation: SellerConversation?,
        wasFirstObservedThisRun _: Bool,
        now: Date
    ) -> VerifiedOpportunity? {
        guard baseline.validSampleCount >= 5,
              listing.status == .active,
              let assessment = MarketplaceStatistics.assess(
                listingPrice: listing.priceCNY,
                against: baseline
              ),
              let conversation,
              conversation.classification == .human,
              conversation.confirmsExactProduct,
              conversation.confirmsWholeProductPrice,
              conversation.confirmsKeyStatus,
              conversation.supportsPlatformProtection
        else {
            return nil
        }

        let risk: OpportunityRisk
        switch assessment.band {
        case .anomalouslyLow:
            risk = .anomalouslyLow
        case .potentialOpportunity:
            risk = .inspectionRequired
        default:
            risk = .normal
        }
        return VerifiedOpportunity(
            id: "opportunity-\(listing.id)-\(Int(now.timeIntervalSince1970))",
            productID: listing.productID,
            listingID: listing.id,
            baselineID: baseline.id,
            deviation: assessment.deviation,
            risk: risk,
            verifiedAt: now
        )
    }
}
