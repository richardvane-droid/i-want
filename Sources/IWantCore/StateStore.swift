import Foundation

public struct DataPaths: Sendable {
    public let root: URL
    public let stateFile: URL
    public let inboxDirectory: URL
    public let reportDirectory: URL

    public var conversationAutomationFile: URL {
        root.appendingPathComponent("xianyu-conversation-automation.json")
    }

    public var conversationAutomationProfileDirectory: URL {
        root.appendingPathComponent("xianyu-browser-profile", isDirectory: true)
    }

    public var conversationAutomationRunDirectory: URL {
        root.appendingPathComponent("xianyu-automation-runs", isDirectory: true)
    }

    public init(root: URL) {
        self.root = root
        self.stateFile = root.appendingPathComponent("state.json")
        self.inboxDirectory = root.appendingPathComponent("inbox", isDirectory: true)
        self.reportDirectory = root.appendingPathComponent("reports", isDirectory: true)
    }

    public static func defaultPaths(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> DataPaths {
        if let override = environment["IWANT_DATA_DIR"], !override.isEmpty {
            return DataPaths(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        if let configured = UserDefaults.standard.string(forKey: "IWantLocalDataDirectory"),
           !configured.isEmpty {
            return DataPaths(root: URL(fileURLWithPath: configured, isDirectory: true))
        }
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return DataPaths(root: base.appendingPathComponent("IWant", isDirectory: true))
    }
}

public enum StateStoreError: LocalizedError {
    case invalidInboxFile(URL, Error)

    public var errorDescription: String? {
        switch self {
        case let .invalidInboxFile(url, error):
            "无法读取导入文件 \(url.lastPathComponent)：\(error.localizedDescription)"
        }
    }
}

public final class StateStore: @unchecked Sendable {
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

    public func prepareDirectories() throws {
        try fileManager.createDirectory(at: paths.root, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: paths.inboxDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: paths.reportDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(
            at: paths.conversationAutomationRunDirectory,
            withIntermediateDirectories: true
        )
    }

    public func load() throws -> MonitoringState {
        try prepareDirectories()
        guard fileManager.fileExists(atPath: paths.stateFile.path) else {
            let state = DefaultCatalog.makeState()
            try save(state)
            return state
        }
        return try decoder.decode(MonitoringState.self, from: Data(contentsOf: paths.stateFile))
    }

    public func save(_ state: MonitoringState) throws {
        try prepareDirectories()
        let data = try encoder.encode(state)
        let temporary = paths.root.appendingPathComponent("state.json.tmp-\(UUID().uuidString)")
        try data.write(to: temporary, options: [.atomic])
        if fileManager.fileExists(atPath: paths.stateFile.path) {
            _ = try fileManager.replaceItemAt(paths.stateFile, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: paths.stateFile)
        }
    }

    public func loadInbox() throws -> IngestionBatch {
        try prepareDirectories()
        let files = try fileManager.contentsOfDirectory(
            at: paths.inboxDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        var combined = IngestionBatch()
        for file in files where file.pathExtension.lowercased() == "json" {
            do {
                let batch = try decoder.decode(IngestionBatch.self, from: Data(contentsOf: file))
                combined.updates.append(contentsOf: batch.updates)
                combined.communityDiscussions.append(contentsOf: batch.communityDiscussions)
                combined.featureSpeculations.append(contentsOf: batch.featureSpeculations)
                combined.listings.append(contentsOf: batch.listings)
                combined.sellerConversations.append(contentsOf: batch.sellerConversations)
                combined.sourceFailures.append(contentsOf: batch.sourceFailures)
                combined.sourceSuccesses = (combined.sourceSuccesses ?? [])
                    + (batch.sourceSuccesses ?? [])
            } catch {
                throw StateStoreError.invalidInboxFile(file, error)
            }
        }
        return combined
    }

    public func saveReport(_ report: RollingReport) throws -> URL {
        try prepareDirectories()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = paths.reportDirectory
            .appendingPathComponent("report-\(formatter.string(from: report.generatedAt)).txt")
        try Data(report.body.utf8).write(to: url, options: [.atomic])
        return url
    }

    public func exportState(_ state: MonitoringState, to url: URL) throws {
        try encoder.encode(state).write(to: url, options: [.atomic])
    }
}
