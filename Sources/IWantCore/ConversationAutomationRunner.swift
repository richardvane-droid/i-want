import Foundation

public enum ConversationAutomationRunnerMode: String, Sendable {
    case doctor
    case login
    case run
    case poll
}

public enum ConversationAutomationRunner {
    public static func execute(
        mode: ConversationAutomationRunnerMode,
        task: ConversationAutomationTask? = nil,
        paths: DataPaths,
        runnerURL: URL? = nil
    ) throws -> ConversationAutomationEvent {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: paths.conversationAutomationRunDirectory,
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: paths.conversationAutomationProfileDirectory,
            withIntermediateDirectories: true
        )
        let runDirectory = paths.conversationAutomationRunDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: runDirectory, withIntermediateDirectories: true)

        let resultURL = runDirectory.appendingPathComponent("result.json")
        let errorURL = runDirectory.appendingPathComponent("stderr.txt")
        let taskURL = runDirectory.appendingPathComponent("task.json")
        if let task {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(task).write(to: taskURL, options: [.atomic])
        }

        let resolvedRunner = try runnerURL ?? resolveRunnerURL()
        guard fileManager.fileExists(atPath: resolvedRunner.path) else {
            throw ConversationAutomationError.runnerNotFound
        }
        guard findNodeExecutable() != nil else {
            throw ConversationAutomationError.nodeNotFound
        }

        _ = fileManager.createFile(atPath: errorURL.path, contents: nil)
        let errorHandle = try FileHandle(forWritingTo: errorURL)
        defer { try? errorHandle.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "node",
            resolvedRunner.path,
            "--mode", mode.rawValue,
            "--result", resultURL.path,
            "--profile", paths.conversationAutomationProfileDirectory.path
        ] + (task == nil ? [] : ["--task", taskURL.path])
        var environment = ProcessInfo.processInfo.environment
        let existingPath = environment["PATH"] ?? ""
        environment["PATH"] = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            existingPath
        ].joined(separator: ":")
        process.environment = environment
        process.standardError = errorHandle
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        let errorDetail = (try? String(contentsOf: errorURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard process.terminationStatus == 0 else {
            throw ConversationAutomationError.runnerFailed(
                process.terminationStatus,
                errorDetail
            )
        }
        guard fileManager.fileExists(atPath: resultURL.path) else {
            throw ConversationAutomationError.missingRunnerResult
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(
            ConversationAutomationEvent.self,
            from: Data(contentsOf: resultURL)
        )
    }

    public static func resolveRunnerURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> URL {
        var candidates: [URL] = []
        if let override = environment["IWANT_XIANYU_RUNNER"], !override.isEmpty {
            candidates.append(URL(fileURLWithPath: override))
        }
        if let resources = Bundle.main.resourceURL {
            candidates.append(
                resources
                    .appendingPathComponent("Automation", isDirectory: true)
                    .appendingPathComponent("xianyu-web-runner.mjs")
            )
        }
        candidates.append(
            URL(
                fileURLWithPath: fileManager.currentDirectoryPath,
                isDirectory: true
            )
            .appendingPathComponent("Automation", isDirectory: true)
            .appendingPathComponent("xianyu-web-runner.mjs")
        )
        if let match = candidates.first(where: {
            fileManager.fileExists(atPath: $0.path)
        }) {
            return match
        }
        throw ConversationAutomationError.runnerNotFound
    }

    private static func findNodeExecutable(
        fileManager: FileManager = .default
    ) -> URL? {
        [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
            "/usr/bin/node"
        ]
        .map(URL.init(fileURLWithPath:))
        .first(where: { fileManager.isExecutableFile(atPath: $0.path) })
    }
}
