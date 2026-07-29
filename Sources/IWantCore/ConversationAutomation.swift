import Foundation

public enum ConversationAutomationTaskKind: String, Codable, Sendable {
    case initialContact
    case followUp

    public var displayName: String {
        switch self {
        case .initialContact: "首次核验"
        case .followUp: "唯一一次补问"
        }
    }
}

public enum ConversationAutomationStatus: String, Codable, Sendable {
    case draftReady
    case loginRequired
    case awaitingSendConfirmation
    case waitingForReply
    case replyCaptured
    case completed
    case blocked

    public var displayName: String {
        switch self {
        case .draftReady: "草稿已排队"
        case .loginRequired: "需要本人登录"
        case .awaitingSendConfirmation: "草稿已填入，等待点击发送"
        case .waitingForReply: "已发送，等待回复"
        case .replyCaptured: "已自动导入回复"
        case .completed: "已完成"
        case .blocked: "页面或风控阻断"
        }
    }

    public var isTerminal: Bool {
        self == .replyCaptured || self == .completed
    }
}

public struct ConversationAutomationTask: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var listingID: String
    public var productID: String
    public var kind: ConversationAutomationTaskKind
    public var status: ConversationAutomationStatus
    public var targetURL: URL
    public var message: String
    public var createdAt: Date
    public var updatedAt: Date
    public var sentAt: Date?
    public var conversationURL: URL?
    public var observedMessageFingerprints: [String]
    public var lastDetail: String?

    public init(
        id: String,
        listingID: String,
        productID: String,
        kind: ConversationAutomationTaskKind,
        status: ConversationAutomationStatus = .draftReady,
        targetURL: URL,
        message: String,
        createdAt: Date,
        updatedAt: Date,
        sentAt: Date? = nil,
        conversationURL: URL? = nil,
        observedMessageFingerprints: [String] = [],
        lastDetail: String? = nil
    ) {
        self.id = id
        self.listingID = listingID
        self.productID = productID
        self.kind = kind
        self.status = status
        self.targetURL = targetURL
        self.message = message
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sentAt = sentAt
        self.conversationURL = conversationURL
        self.observedMessageFingerprints = observedMessageFingerprints
        self.lastDetail = lastDetail
    }
}

public struct ConversationAutomationQueue: Codable, Sendable {
    public var schemaVersion: Int
    public var updatedAt: Date
    public var tasks: [ConversationAutomationTask]

    public init(
        schemaVersion: Int = 1,
        updatedAt: Date = Date(),
        tasks: [ConversationAutomationTask] = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.tasks = tasks
    }
}

public enum ConversationAutomationOutcome: String, Codable, Sendable {
    case ready
    case loginRequired
    case draftFilled
    case sent
    case noReply
    case replyCaptured
    case blocked
}

public struct ConversationAutomationEvent: Codable, Sendable {
    public var taskID: String
    public var outcome: ConversationAutomationOutcome
    public var occurredAt: Date
    public var detail: String?
    public var conversationURL: URL?
    public var reply: String?
    public var observedMessageFingerprints: [String]

    public init(
        taskID: String,
        outcome: ConversationAutomationOutcome,
        occurredAt: Date = Date(),
        detail: String? = nil,
        conversationURL: URL? = nil,
        reply: String? = nil,
        observedMessageFingerprints: [String] = []
    ) {
        self.taskID = taskID
        self.outcome = outcome
        self.occurredAt = occurredAt
        self.detail = detail
        self.conversationURL = conversationURL
        self.reply = reply
        self.observedMessageFingerprints = observedMessageFingerprints
    }
}

public enum ConversationAutomationError: LocalizedError {
    case taskNotFound
    case listingNotFound
    case invalidTargetURL
    case runnerNotFound
    case nodeNotFound
    case runnerFailed(Int32, String)
    case missingRunnerResult
    case replyMissing

    public var errorDescription: String? {
        switch self {
        case .taskNotFound: "找不到闲鱼自动会话任务"
        case .listingNotFound: "自动会话关联的挂牌已不存在"
        case .invalidTargetURL: "自动会话只允许打开闲鱼官方 HTTPS 页面"
        case .runnerNotFound: "找不到闲鱼浏览器助手，请重新构建或安装应用"
        case .nodeNotFound: "找不到 Node.js，请先安装本机浏览器助手环境"
        case let .runnerFailed(status, detail):
            "闲鱼浏览器助手失败（\(status)）：\(detail)"
        case .missingRunnerResult: "闲鱼浏览器助手没有返回有效结果"
        case .replyMissing: "浏览器助手报告有回复，但未提供回复正文"
        }
    }
}

public final class ConversationAutomationStore: @unchecked Sendable {
    public let paths: DataPaths
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(paths: DataPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    public convenience init() throws {
        try self.init(paths: .defaultPaths())
    }

    public func load() throws -> ConversationAutomationQueue {
        guard fileManager.fileExists(atPath: paths.conversationAutomationFile.path) else {
            return ConversationAutomationQueue()
        }
        return try decoder.decode(
            ConversationAutomationQueue.self,
            from: Data(contentsOf: paths.conversationAutomationFile)
        )
    }

    public func save(_ queue: ConversationAutomationQueue) throws {
        try fileManager.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let data = try encoder.encode(queue)
        let temporary = paths.root.appendingPathComponent(
            "xianyu-conversation-automation.json.tmp-\(UUID().uuidString)"
        )
        try data.write(to: temporary, options: [.atomic])
        if fileManager.fileExists(atPath: paths.conversationAutomationFile.path) {
            _ = try fileManager.replaceItemAt(
                paths.conversationAutomationFile,
                withItemAt: temporary
            )
        } else {
            try fileManager.moveItem(at: temporary, to: paths.conversationAutomationFile)
        }
    }
}

public enum ConversationAutomationPlanner {
    public static func refresh(
        state: MonitoringState,
        existing: ConversationAutomationQueue,
        now: Date = Date()
    ) -> ConversationAutomationQueue {
        var tasksByID = Dictionary(uniqueKeysWithValues: existing.tasks.map { ($0.id, $0) })
        let contactedSince = now.addingTimeInterval(-24 * 60 * 60)
        let contactedCount = state.sellerConversations.filter {
            $0.firstContactAt >= contactedSince
        }.count
        let activeInitialTaskCount = tasksByID.values.filter {
            $0.kind == .initialContact
                && !$0.status.isTerminal
                && $0.status != .blocked
        }.count
        var remaining = max(
            0,
            SellerContactPolicy.maximumInitialContactsPerRollingDay
                - contactedCount
                - activeInitialTaskCount
        )

        let candidates = state.listings.compactMap {
            listing -> (MarketplaceListing, LowPriceAssessment)? in
            guard listing.status == .active,
                  ManualMarketplaceService.isAllowedListingURL(listing.listingURL),
                  state.sellerConversations.contains(where: {
                      $0.listingID == listing.id
                  }) == false,
                  tasksByID["xianyu-initial-\(listing.id)"] == nil,
                  let baseline = state.priceBaselines
                    .filter({
                        $0.productID == listing.productID
                            && $0.variantID == listing.variantID
                            && $0.groupKey == listing.groupKey
                            && $0.validSampleCount >= 5
                    })
                    .max(by: { $0.capturedAt < $1.capturedAt }),
                  let assessment = MarketplaceStatistics.assess(
                    listingPrice: listing.priceCNY,
                    against: baseline
                  )
            else { return nil }
            return (listing, assessment)
        }
        .sorted(by: { $0.1.deviation > $1.1.deviation })

        for (listing, _) in candidates where remaining > 0 {
            let task = makeTask(listing: listing, kind: .initialContact, now: now)
            tasksByID[task.id] = task
            remaining -= 1
        }

        for conversation in state.sellerConversations {
            guard conversation.followUpAt == nil,
                  SellerContactPolicy.canFollowUp(conversation, now: now),
                  let listing = state.listings.first(where: {
                      $0.id == conversation.listingID
                  }),
                  listing.status == .active,
                  ManualMarketplaceService.isAllowedListingURL(listing.listingURL)
            else { continue }
            let id = "xianyu-follow-up-\(listing.id)"
            if tasksByID[id] == nil {
                let task = makeTask(listing: listing, kind: .followUp, now: now)
                tasksByID[id] = task
            }
        }

        let tasks = tasksByID.values
            .filter { task in
                state.listings.contains(where: { $0.id == task.listingID })
            }
            .sorted {
                if $0.status == $1.status {
                    return $0.createdAt < $1.createdAt
                }
                return statusPriority($0.status) < statusPriority($1.status)
            }
        return ConversationAutomationQueue(updatedAt: now, tasks: tasks)
    }

    public static func enqueue(
        listing: MarketplaceListing,
        state: MonitoringState,
        existing: ConversationAutomationQueue,
        now: Date = Date()
    ) throws -> ConversationAutomationQueue {
        guard listing.status == .active,
              ManualMarketplaceService.isAllowedListingURL(listing.listingURL)
        else {
            throw ConversationAutomationError.invalidTargetURL
        }
        let hasConversation = state.sellerConversations.contains {
            $0.listingID == listing.id
        }
        let kind: ConversationAutomationTaskKind = hasConversation ? .followUp : .initialContact
        if kind == .initialContact,
           !SellerContactPolicy.canMakeInitialContact(
               conversations: state.sellerConversations,
               now: now
           ) {
            throw ManualMarketplaceError.initialContactLimitReached
        }
        if kind == .followUp,
           let conversation = state.sellerConversations.first(where: {
               $0.listingID == listing.id
           }),
           !SellerContactPolicy.canFollowUp(conversation, now: now) {
            throw ManualMarketplaceError.followUpTooSoon
        }
        var queue = existing
        let task = makeTask(listing: listing, kind: kind, now: now)
        if let index = queue.tasks.firstIndex(where: { $0.id == task.id }) {
            if queue.tasks[index].status.isTerminal || queue.tasks[index].status == .blocked {
                queue.tasks[index] = task
            }
        } else {
            queue.tasks.append(task)
        }
        queue.updatedAt = now
        return queue
    }

    private static func makeTask(
        listing: MarketplaceListing,
        kind: ConversationAutomationTaskKind,
        now: Date
    ) -> ConversationAutomationTask {
        ConversationAutomationTask(
            id: kind == .initialContact
                ? "xianyu-initial-\(listing.id)"
                : "xianyu-follow-up-\(listing.id)",
            listingID: listing.id,
            productID: listing.productID,
            kind: kind,
            targetURL: listing.listingURL,
            message: kind == .initialContact
                ? SellerContactPolicy.initialQuestion(for: listing)
                : SellerContactPolicy.followUpQuestion(for: listing),
            createdAt: now,
            updatedAt: now
        )
    }

    private static func statusPriority(_ status: ConversationAutomationStatus) -> Int {
        switch status {
        case .awaitingSendConfirmation: 0
        case .draftReady, .loginRequired: 1
        case .waitingForReply: 2
        case .blocked: 3
        case .replyCaptured, .completed: 4
        }
    }
}

public final class ConversationAutomationService: @unchecked Sendable {
    private let stateStore: StateStore
    private let automationStore: ConversationAutomationStore

    public init(stateStore: StateStore) {
        self.stateStore = stateStore
        self.automationStore = ConversationAutomationStore(paths: stateStore.paths)
    }

    @discardableResult
    public func refresh(now: Date = Date()) throws -> ConversationAutomationQueue {
        let queue = ConversationAutomationPlanner.refresh(
            state: try stateStore.load(),
            existing: try automationStore.load(),
            now: now
        )
        try automationStore.save(queue)
        return queue
    }

    @discardableResult
    public func enqueue(
        listingID: String,
        now: Date = Date()
    ) throws -> ConversationAutomationQueue {
        let state = try stateStore.load()
        guard let listing = state.listings.first(where: { $0.id == listingID }) else {
            throw ConversationAutomationError.listingNotFound
        }
        let queue = try ConversationAutomationPlanner.enqueue(
            listing: listing,
            state: state,
            existing: try automationStore.load(),
            now: now
        )
        try automationStore.save(queue)
        return queue
    }

    @discardableResult
    public func apply(
        _ event: ConversationAutomationEvent
    ) throws -> (queue: ConversationAutomationQueue, state: MonitoringState) {
        var queue = try automationStore.load()
        guard let taskIndex = queue.tasks.firstIndex(where: { $0.id == event.taskID }) else {
            throw ConversationAutomationError.taskNotFound
        }
        var task = queue.tasks[taskIndex]
        task.updatedAt = event.occurredAt
        task.lastDetail = event.detail
        if let conversationURL = event.conversationURL,
           ManualMarketplaceService.isAllowedListingURL(conversationURL) {
            task.conversationURL = conversationURL
        }
        if !event.observedMessageFingerprints.isEmpty {
            task.observedMessageFingerprints = Array(
                Set(task.observedMessageFingerprints + event.observedMessageFingerprints)
            ).sorted()
        }

        var state = try stateStore.load()
        guard let listing = state.listings.first(where: { $0.id == task.listingID }) else {
            throw ConversationAutomationError.listingNotFound
        }

        switch event.outcome {
        case .ready:
            task.status = .draftReady
        case .loginRequired:
            task.status = .loginRequired
        case .draftFilled:
            task.status = .awaitingSendConfirmation
        case .sent:
            let conversation: SellerConversation
            if task.kind == .initialContact {
                if let existing = state.sellerConversations.first(where: {
                    $0.listingID == listing.id
                }) {
                    conversation = existing
                } else {
                    conversation = try ManualMarketplaceService.recordInitialContact(
                        listing: listing,
                        existingConversation: nil,
                        allConversations: state.sellerConversations,
                        now: event.occurredAt
                    )
                }
            } else {
                let existing = state.sellerConversations.first {
                    $0.listingID == listing.id
                }
                if existing?.followUpAt != nil, let existing {
                    conversation = existing
                } else {
                    conversation = try ManualMarketplaceService.recordFollowUp(
                        listing: listing,
                        conversation: existing,
                        now: event.occurredAt
                    )
                }
            }
            let result = try MonitoringEngine(store: stateStore).run(
                productID: listing.productID,
                now: event.occurredAt,
                additionalBatch: IngestionBatch(
                    listings: [listing],
                    sellerConversations: [conversation]
                )
            )
            state = result.state
            task.sentAt = event.occurredAt
            task.status = .waitingForReply
        case .noReply:
            task.status = .waitingForReply
        case .replyCaptured:
            guard let reply = event.reply?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !reply.isEmpty
            else {
                throw ConversationAutomationError.replyMissing
            }
            let conversation = try ManualMarketplaceService.recordReply(
                listing: listing,
                existingConversation: state.sellerConversations.first {
                    $0.listingID == listing.id
                },
                allConversations: state.sellerConversations,
                reply: reply,
                confirmsExactProduct: false,
                confirmsWholeProductPrice: false,
                confirmsKeyStatus: false,
                supportsPlatformProtection: false,
                now: event.occurredAt
            )
            let result = try MonitoringEngine(store: stateStore).run(
                productID: listing.productID,
                now: event.occurredAt,
                additionalBatch: IngestionBatch(
                    listings: [listing],
                    sellerConversations: [conversation]
                )
            )
            state = result.state
            task.status = .replyCaptured
        case .blocked:
            task.status = .blocked
        }

        queue.tasks[taskIndex] = task
        queue.updatedAt = event.occurredAt
        try automationStore.save(queue)
        return (queue, state)
    }
}
