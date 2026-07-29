import Foundation

public struct WatchlistConfiguration: Codable, Sendable {
    public var schemaVersion: Int
    public var products: [TrackedProduct]
    public var settings: AppSettings

    public init(
        schemaVersion: Int = 1,
        products: [TrackedProduct],
        settings: AppSettings
    ) {
        self.schemaVersion = schemaVersion
        self.products = products
        self.settings = settings
    }
}

public enum ConfigurationIO {
    public static func export(
        state: MonitoringState,
        to url: URL
    ) throws {
        let configuration = WatchlistConfiguration(
            products: state.products,
            settings: state.settings
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(configuration).write(to: url, options: [.atomic])
    }

    public static func importing(
        from url: URL,
        into state: MonitoringState
    ) throws -> MonitoringState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let configuration = try decoder.decode(
            WatchlistConfiguration.self,
            from: Data(contentsOf: url)
        )
        var result = state
        result.products = configuration.products
        result.settings = configuration.settings
        return result
    }
}
