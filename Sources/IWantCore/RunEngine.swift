import Foundation

public struct RunResult: Sendable {
    public var report: RollingReport
    public var reportURL: URL
    public var state: MonitoringState
}

public final class MonitoringEngine: @unchecked Sendable {
    private let store: StateStore

    public init(store: StateStore) {
        self.store = store
    }

    public func run(
        productID: String? = nil,
        now: Date = Date(),
        additionalBatch: IngestionBatch = IngestionBatch()
    ) throws -> RunResult {
        var state = try store.load()
        state.lastRunAt = now
        var batch = try store.loadInbox()
        batch.append(additionalBatch)
        let enabledIDs = Set(state.products.filter(\.enabled).map(\.id))
        let selectedIDs: Set<String> = productID.map { [$0] } ?? enabledIDs
        var newUpdates: [ProductUpdate] = []
        var marketSummaries: [String: String] = [:]

        for var update in batch.updates where selectedIDs.contains(update.productID) {
            update = EvidencePolicy.normalized(update)
            guard EvidencePolicy.isUsable(update) else { continue }
            let key = "\(update.productID)|\(update.id)"
            let alreadySeenSameContent = state.productInformationBaseline.contains {
                $0.key.hasPrefix("\(update.productID)|")
                    && $0.value == update.contentFingerprint
            }
            guard state.productInformationBaseline[key] != update.contentFingerprint,
                  !alreadySeenSameContent
            else { continue }
            state.productInformationBaseline[key] = update.contentFingerprint
            if let index = state.updates.firstIndex(where: { $0.id == update.id }) {
                state.updates[index] = update
            } else {
                state.updates.append(update)
            }
            newUpdates.append(update)
        }

        for discussion in batch.communityDiscussions where selectedIDs.contains(discussion.productID) {
            let key = "\(discussion.productID)|\(discussion.id)"
            let isNew = state.communityBaseline[key] != discussion.contentFingerprint
            state.communityBaseline[key] = discussion.contentFingerprint
            if let index = state.communityDiscussions.firstIndex(where: { $0.id == discussion.id }) {
                state.communityDiscussions[index] = discussion
            } else {
                state.communityDiscussions.append(discussion)
            }
            guard isNew,
                  now.timeIntervalSince(discussion.source.originalPublishedAt) <= 24 * 60 * 60,
                  discussion.hasVerifiableEvidence,
                  discussion.changesPurchaseDecision,
                  discussion.discussionRising || discussion.firstObservedAt == discussion.lastObservedAt
            else { continue }
            newUpdates.append(ProductUpdate(
                id: "community-\(discussion.id)",
                productID: discussion.productID,
                fact: discussion.summary,
                impact: "社群证据可能改变当前购买判断，仍需结合原始材料核验",
                isRumor: discussion.source.grade == .c,
                evidence: [discussion.source],
                firstObservedAt: discussion.firstObservedAt,
                lastObservedAt: discussion.lastObservedAt,
                contentFingerprint: discussion.contentFingerprint
            ))
        }

        for speculation in batch.featureSpeculations where selectedIDs.contains(speculation.productID) {
            let key = "\(speculation.productID)|\(speculation.id)"
            state.communityBaseline[key] = speculation.contentFingerprint
            if let index = state.featureSpeculations.firstIndex(where: { $0.id == speculation.id }) {
                state.featureSpeculations[index] = speculation
            } else {
                state.featureSpeculations.append(speculation)
            }
        }

        let selectedListings = batch.listings.filter { selectedIDs.contains($0.productID) }
        let firstObservedListingIDs = Set(selectedListings.compactMap { listing in
            let exists = state.listings.contains {
                $0.id == listing.id
                    || $0.crossDayDeduplicationKey == listing.crossDayDeduplicationKey
            }
            return exists ? nil : listing.id
        })
        mergeListings(
            selectedListings,
            into: &state,
            marketSummaries: &marketSummaries
        )
        mergeConversations(batch.sellerConversations, into: &state)

        let freshBaselines = MarketplaceStatistics.baselines(listings: state.listings, now: now)
        for baseline in freshBaselines {
            state.priceBaselines.removeAll {
                $0.productID == baseline.productID
                    && $0.variantID == baseline.variantID
                    && $0.groupKey == baseline.groupKey
                    && MarketplaceStatistics.beijingCalendar.isDate(
                        $0.capturedAt,
                        inSameDayAs: now
                    )
            }
            state.priceBaselines.append(baseline)
        }

        for index in state.products.indices
        where selectedIDs.contains(state.products[index].id) && state.products[index].firstBaselinePending {
            let product = state.products[index]
            let baselines = freshBaselines.filter { $0.productID == product.id }
            if baselines.isEmpty {
                marketSummaries[product.id] = "首次基线：过去14日有效挂牌 n=0｜样本不足，继续等待有效整机样本"
            } else {
                marketSummaries[product.id] = firstBaselineSummary(baselines)
                state.products[index].firstBaselinePending = false
            }
        }

        var opportunities: [VerifiedOpportunity] = []
        let incomingListingIDs = Set(batch.listings.map(\.id))
        for listing in state.listings where incomingListingIDs.contains(listing.id) {
            guard !state.verifiedOpportunities.contains(where: {
                $0.listingID == listing.id
            }) else {
                continue
            }
            guard let baseline = state.priceBaselines
                .filter({
                    $0.productID == listing.productID
                        && $0.variantID == listing.variantID
                        && $0.groupKey == listing.groupKey
                        && $0.validSampleCount >= 5
                })
                .max(by: { $0.capturedAt < $1.capturedAt })
            else { continue }
            let conversation = state.sellerConversations.first { $0.listingID == listing.id }
            if let opportunity = OpportunityEvaluator.evaluate(
                listing: listing,
                baseline: baseline,
                conversation: conversation,
                wasFirstObservedThisRun: firstObservedListingIDs.contains(listing.id),
                now: now
            ) {
                opportunities.append(opportunity)
                state.verifiedOpportunities.append(opportunity)
                marketSummaries[listing.productID] =
                    "已核验机会：\(listing.title) ¥\(PriceFieldRenderer.integer(listing.priceCNY))｜人工回复及平台保障已确认"
            }
        }

        state.sourceFailures = mergeFailures(
            existing: state.sourceFailures,
            incoming: batch.sourceFailures,
            successfulSourceNames: Set(batch.sourceSuccesses ?? [])
        )
        state.lastSuccessfulRunAt = now
        let report = ReportGenerator.make(
            state: state,
            updatesThisRun: newUpdates,
            marketSummaries: marketSummaries,
            opportunitiesThisRun: opportunities,
            now: now
        )
        state.reports.append(report)
        try store.save(state)
        let reportURL = try store.saveReport(report)
        return RunResult(report: report, reportURL: reportURL, state: state)
    }

    private func mergeListings(
        _ listings: [MarketplaceListing],
        into state: inout MonitoringState,
        marketSummaries: inout [String: String]
    ) {
        for raw in listings {
            let listing = ListingCleaner.normalize(raw)
            let baselineKey = "\(listing.productID)|\(listing.crossDayDeduplicationKey)"
            let fingerprint = StableFingerprint.make([
                listing.title,
                listing.description,
                "\(listing.priceCNY)",
                listing.status.rawValue
            ])
            let oldFingerprint = state.marketplaceBaseline[baselineKey]
            state.marketplaceBaseline[baselineKey] = fingerprint

            if let index = state.listings.firstIndex(where: {
                $0.id == listing.id || $0.crossDayDeduplicationKey == listing.crossDayDeduplicationKey
            }) {
                let old = state.listings[index]
                state.listings[index] = listing
                if oldFingerprint != fingerprint {
                    let event: String
                    if old.priceCNY != listing.priceCNY {
                        event = "价格由¥\(PriceFieldRenderer.integer(old.priceCNY))变为¥\(PriceFieldRenderer.integer(listing.priceCNY))"
                    } else {
                        event = "商品状态变为\(listing.status.rawValue)"
                    }
                    marketSummaries[listing.productID] = "\(listing.title)：\(event)｜闲鱼抓取变化"
                }
            } else {
                state.listings.append(listing)
                if listing.isValidPriceSample {
                    marketSummaries[listing.productID] =
                        "\(listing.title)：新增有效挂牌¥\(PriceFieldRenderer.integer(listing.priceCNY))｜仅进入核验队列"
                }
            }
        }
    }

    private func mergeConversations(_ incoming: [SellerConversation], into state: inout MonitoringState) {
        for var conversation in incoming {
            let result = SellerReplyClassifier.classify(conversation)
            conversation.classification = result.0
            conversation.classificationReason = result.1
            if let index = state.sellerConversations.firstIndex(where: { $0.id == conversation.id }) {
                state.sellerConversations[index] = conversation
            } else {
                state.sellerConversations.append(conversation)
            }
        }
    }

    private func firstBaselineSummary(_ baselines: [PriceBaseline]) -> String {
        let groups = baselines.map { baseline in
            let average = baseline.averageListingPriceCNY
                .map { "均价¥\(PriceFieldRenderer.integer($0))" }
                ?? "不计算均价"
            let median = baseline.medianListingPriceCNY
                .map { "中位数¥\(PriceFieldRenderer.integer($0))" }
                ?? "中位数无"
            let p25 = baseline.p25ListingPriceCNY.map(PriceFieldRenderer.integer) ?? "-"
            let p75 = baseline.p75ListingPriceCNY.map(PriceFieldRenderer.integer) ?? "-"
            return "\(baseline.groupLabel) n=\(baseline.validSampleCount)，\(average)，\(median)，25%～75% ¥\(p25)～¥\(p75)，\(baseline.reliability.displayName)"
        }
        return "首次基线：\(groups.joined(separator: "；"))"
    }

    private func mergeFailures(
        existing: [SourceFailure],
        incoming: [SourceFailure],
        successfulSourceNames: Set<String>
    ) -> [SourceFailure] {
        var result = existing.filter {
            !successfulSourceNames.contains($0.sourceName)
        }
        for failure in incoming {
            if let index = result.firstIndex(where: { $0.sourceName == failure.sourceName }) {
                var updated = failure
                updated.consecutiveCount = max(
                    failure.consecutiveCount,
                    result[index].consecutiveCount + 1
                )
                result[index] = updated
            } else {
                result.append(failure)
            }
        }
        return result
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

public enum EvidencePolicy {
    public static func isUsable(_ update: ProductUpdate) -> Bool {
        !update.fact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !update.impact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && update.evidence.contains(where: { $0.kind != .searchSnippet })
    }

    public static func normalized(_ update: ProductUpdate) -> ProductUpdate {
        var result = update
        result.evidence = update.evidence.map { evidence in
            var normalized = evidence
            switch evidence.kind {
            case .official, .regulatory, .firstPartyDocument:
                break
            case .originalMedia, .independentReport:
                if normalized.grade == .a { normalized.grade = .b }
            case .communityPost, .sellerClaim, .searchSnippet:
                normalized.grade = .c
            }
            return normalized
        }
        if update.productID == "apple-foldable",
           !result.evidence.contains(where: { $0.kind == .official }) {
            result.isRumor = true
        }
        return result
    }
}
