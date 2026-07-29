import Foundation

public struct ProductMatchRule: Codable, Hashable, Sendable {
    public var productID: String
    public var terms: [String]
    public var excludedTerms: [String]

    public init(
        productID: String,
        terms: [String],
        excludedTerms: [String] = []
    ) {
        self.productID = productID
        self.terms = terms
        self.excludedTerms = excludedTerms
    }
}

public struct FeedSourceDefinition: Codable, Hashable, Sendable {
    public var id: String
    public var displayName: String
    public var endpoint: URL
    public var publisher: String
    public var grade: EvidenceGrade
    public var kind: EvidenceKind
    public var rules: [ProductMatchRule]

    public init(
        id: String,
        displayName: String,
        endpoint: URL,
        publisher: String,
        grade: EvidenceGrade = .a,
        kind: EvidenceKind = .official,
        rules: [ProductMatchRule]
    ) {
        self.id = id
        self.displayName = displayName
        self.endpoint = endpoint
        self.publisher = publisher
        self.grade = grade
        self.kind = kind
        self.rules = rules
    }
}

public struct FeedItem: Hashable, Sendable {
    public var id: String
    public var title: String
    public var summary: String
    public var url: URL
    public var publishedAt: Date

    public init(
        id: String,
        title: String,
        summary: String,
        url: URL,
        publishedAt: Date
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.url = url
        self.publishedAt = publishedAt
    }
}

public enum NetworkSourceError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case responseTooLarge(Int)
    case invalidFeed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "服务器返回的不是 HTTP 响应"
        case let .httpStatus(status):
            "服务器返回 HTTP \(status)"
        case let .responseTooLarge(bytes):
            "响应超过安全上限（\(bytes) 字节）"
        case let .invalidFeed(message):
            "无法解析订阅源：\(message)"
        }
    }
}

public protocol SourceHTTPClient: Sendable {
    func get(_ url: URL) async throws -> Data
}

public struct URLSessionSourceHTTPClient: SourceHTTPClient {
    public var timeout: TimeInterval
    public var maximumResponseBytes: Int

    public init(
        timeout: TimeInterval = 25,
        maximumResponseBytes: Int = 5 * 1_024 * 1_024
    ) {
        self.timeout = timeout
        self.maximumResponseBytes = maximumResponseBytes
    }

    public func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadRevalidatingCacheData
        request.setValue(
            "IWantMonitor/1.0 (personal local product monitor)",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue(
            "application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, text/html;q=0.8",
            forHTTPHeaderField: "Accept"
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NetworkSourceError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw NetworkSourceError.httpStatus(http.statusCode)
        }
        guard data.count <= maximumResponseBytes else {
            throw NetworkSourceError.responseTooLarge(data.count)
        }
        return data
    }
}

public enum FeedParser {
    public static func parse(_ data: Data, baseURL: URL) throws -> [FeedItem] {
        let delegate = FeedXMLDelegate(baseURL: baseURL)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            let message = parser.parserError?.localizedDescription ?? "未知 XML 错误"
            throw NetworkSourceError.invalidFeed(message)
        }
        return delegate.items
    }
}

public struct OfficialFeedSourceModule: SourceModule {
    public let definition: FeedSourceDefinition
    private let client: any SourceHTTPClient

    public var id: String { definition.id }
    public var displayName: String { definition.displayName }

    public init(
        definition: FeedSourceDefinition,
        client: any SourceHTTPClient = URLSessionSourceHTTPClient()
    ) {
        self.definition = definition
        self.client = client
    }

    public func collect(since: Date, now: Date) async throws -> IngestionBatch {
        let data = try await client.get(definition.endpoint)
        let items = try FeedParser.parse(data, baseURL: definition.endpoint)
        let lowerBound = max(since, now.addingTimeInterval(-7 * 86_400))
        var updates: [ProductUpdate] = []

        for item in items
        where item.publishedAt >= lowerBound
            && item.publishedAt <= now.addingTimeInterval(5 * 60) {
            let searchable = "\(item.title) \(item.summary)".normalizedForSourceMatching
            for rule in definition.rules where rule.matches(searchable) {
                let identity = StableFingerprint.make([
                    definition.id,
                    rule.productID,
                    item.id,
                    item.url.absoluteString
                ])
                let contentFingerprint = StableFingerprint.make([
                    definition.id,
                    rule.productID,
                    item.title,
                    item.summary,
                    item.url.absoluteString
                ])
                let evidence = SourceEvidence(
                    id: "evidence-\(identity)",
                    title: item.title,
                    publisher: definition.publisher,
                    sourceURL: item.url,
                    originalPublishedAt: item.publishedAt,
                    fetchedAt: now,
                    grade: definition.grade,
                    kind: definition.kind,
                    independentSourceKey: definition.id
                )
                updates.append(ProductUpdate(
                    id: "feed-\(identity)",
                    productID: rule.productID,
                    fact: item.title,
                    impact: "官方来源发布了与该产品直接匹配的新内容；请打开原文核对规格、价格和上市范围",
                    isRumor: false,
                    evidence: [evidence],
                    firstObservedAt: now,
                    lastObservedAt: now,
                    contentFingerprint: contentFingerprint
                ))
            }
        }

        return IngestionBatch(
            updates: updates,
            sourceSuccesses: [definition.id]
        )
    }
}

public struct HTMLListingSourceDefinition: Codable, Hashable, Sendable {
    public var id: String
    public var displayName: String
    public var listingURL: URL
    public var publisher: String
    public var grade: EvidenceGrade
    public var kind: EvidenceKind
    public var rules: [ProductMatchRule]
    public var candidatePathPrefixes: [String]

    public init(
        id: String,
        displayName: String,
        listingURL: URL,
        publisher: String,
        grade: EvidenceGrade = .a,
        kind: EvidenceKind = .official,
        rules: [ProductMatchRule],
        candidatePathPrefixes: [String] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.listingURL = listingURL
        self.publisher = publisher
        self.grade = grade
        self.kind = kind
        self.rules = rules
        self.candidatePathPrefixes = candidatePathPrefixes
    }
}

public struct HTMLArticleLink: Hashable, Sendable {
    public var title: String
    public var url: URL
}

public enum HTMLArticleParser {
    public static func links(in data: Data, baseURL: URL) -> [HTMLArticleLink] {
        guard let html = String(data: data, encoding: .utf8) else { return [] }
        let pattern = #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let expression = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive]
        ) else {
            return []
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        var seen: Set<String> = []
        var result: [HTMLArticleLink] = []

        for match in expression.matches(in: html, range: range) {
            guard let hrefRange = Range(match.range(at: 1), in: html),
                  let bodyRange = Range(match.range(at: 2), in: html),
                  let url = URL(
                    string: String(html[hrefRange]).decodedHTMLEntities,
                    relativeTo: baseURL
                  )?.absoluteURL,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  url.host?.lowercased() == baseURL.host?.lowercased()
            else {
                continue
            }
            let body = String(html[bodyRange])
            let title = attribute(named: "alt", in: body)
                ?? attribute(named: "title", in: body)
                ?? body.cleanedFeedText
            let cleanTitle = title.cleanedFeedText
            guard !cleanTitle.isEmpty, seen.insert(url.absoluteString).inserted else {
                continue
            }
            result.append(HTMLArticleLink(title: cleanTitle, url: url))
        }
        return result
    }

    public static func metadata(
        in data: Data,
        fallbackTitle: String
    ) -> (title: String, publishedAt: Date)? {
        guard let html = String(data: data, encoding: .utf8) else { return nil }
        let title = firstCapture(
            pattern: #"<title[^>]*>([\s\S]*?)</title>"#,
            in: html
        )?.cleanedFeedText ?? fallbackTitle
        let dateValue = firstCapture(
            pattern: #"(?:datePublished|publishDate|publishedAt)[^0-9]{0,80}(20[0-9]{2}-[0-9]{2}-[0-9]{2}(?:T[^"' <]+)?)"#,
            in: html
        ) ?? firstCapture(
            pattern: #"<time[^>]*datetime\s*=\s*["']([^"']+)["']"#,
            in: html
        ) ?? firstCapture(
            pattern: #"\b(20[0-9]{2}-[0-9]{2}-[0-9]{2})\b"#,
            in: html
        ) ?? firstCapture(
            pattern: #"\b(20[0-9]{2}/[0-9]{2}/[0-9]{2})\b"#,
            in: html
        )
        guard let dateValue, let date = FeedDateParser.parse(dateValue) else {
            return nil
        }
        return (title, date)
    }

    private static func attribute(named name: String, in html: String) -> String? {
        firstCapture(
            pattern: #"\#(name)\s*=\s*["']([^"']+)["']"#,
            captureGroup: 1,
            in: html
        )
    }

    private static func firstCapture(
        pattern: String,
        captureGroup: Int = 1,
        in text: String
    ) -> String? {
        guard let expression = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = expression.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range(at: captureGroup), in: text)
        else {
            return nil
        }
        return String(text[swiftRange]).decodedHTMLEntities
    }
}

public struct OfficialHTMLListingSourceModule: SourceModule {
    public let definition: HTMLListingSourceDefinition
    private let client: any SourceHTTPClient

    public var id: String { definition.id }
    public var displayName: String { definition.displayName }

    public init(
        definition: HTMLListingSourceDefinition,
        client: any SourceHTTPClient = URLSessionSourceHTTPClient()
    ) {
        self.definition = definition
        self.client = client
    }

    public func collect(since: Date, now: Date) async throws -> IngestionBatch {
        let listingData = try await client.get(definition.listingURL)
        let links = HTMLArticleParser.links(
            in: listingData,
            baseURL: definition.listingURL
        )
        let lowerBound = max(since, now.addingTimeInterval(-7 * 86_400))
        var updates: [ProductUpdate] = []
        var failures: [SourceFailure] = []
        var visited = 0

        for link in links {
            let searchable = "\(link.title) \(link.url.lastPathComponent)"
                .normalizedForSourceMatching
            let titleMatches = definition.rules.contains { $0.matches(searchable) }
            let pathMatches = definition.candidatePathPrefixes.contains {
                link.url.path.hasPrefix($0)
            }
            guard (titleMatches || pathMatches), visited < 12 else { continue }
            visited += 1

            do {
                let articleData = try await client.get(link.url)
                guard let metadata = HTMLArticleParser.metadata(
                    in: articleData,
                    fallbackTitle: link.title
                ), metadata.publishedAt >= lowerBound,
                   metadata.publishedAt <= now.addingTimeInterval(5 * 60)
                else {
                    continue
                }
                let articleText = String(data: articleData, encoding: .utf8)?
                    .cleanedFeedText ?? ""
                let matchingRules = definition.rules.filter {
                    $0.matches("\(metadata.title) \(articleText)".normalizedForSourceMatching)
                }
                guard !matchingRules.isEmpty else { continue }
                for rule in matchingRules {
                    let identity = StableFingerprint.make([
                        definition.id,
                        rule.productID,
                        link.url.absoluteString
                    ])
                    let fingerprint = StableFingerprint.make([
                        definition.id,
                        rule.productID,
                        metadata.title,
                        link.url.absoluteString
                    ])
                    let evidence = SourceEvidence(
                        id: "evidence-\(identity)",
                        title: metadata.title,
                        publisher: definition.publisher,
                        sourceURL: link.url,
                        originalPublishedAt: metadata.publishedAt,
                        fetchedAt: now,
                        grade: definition.grade,
                        kind: definition.kind,
                        independentSourceKey: definition.id
                    )
                    updates.append(ProductUpdate(
                        id: "html-\(identity)",
                        productID: rule.productID,
                        fact: metadata.title,
                        impact: "官方网页出现与该产品直接匹配的新内容；请打开原文核对规格、价格和上市范围",
                        isRumor: false,
                        evidence: [evidence],
                        firstObservedAt: now,
                        lastObservedAt: now,
                        contentFingerprint: fingerprint
                    ))
                }
            } catch {
                failures.append(SourceFailure(
                    id: "failure-\(definition.id)-\(StableFingerprint.make([link.url.absoluteString]))",
                    sourceName: definition.id,
                    message: "\(definition.displayName)：无法读取 \(link.url.lastPathComponent)：\(error.localizedDescription)",
                    occurredAt: now,
                    consecutiveCount: 1,
                    affectsMonitoring: true
                ))
            }
        }

        return IngestionBatch(
            updates: updates,
            sourceFailures: failures,
            sourceSuccesses: failures.isEmpty ? [definition.id] : nil
        )
    }
}

public struct OfficialDocumentSourceModule: SourceModule {
    public let id: String
    public let displayName: String
    public let documentURL: URL
    public let publisher: String
    public let productID: String
    public let fact: String
    public let impact: String
    public let maximumResponseBytes: Int

    public init(
        id: String,
        displayName: String,
        documentURL: URL,
        publisher: String,
        productID: String,
        fact: String,
        impact: String,
        maximumResponseBytes: Int = 5 * 1_024 * 1_024
    ) {
        self.id = id
        self.displayName = displayName
        self.documentURL = documentURL
        self.publisher = publisher
        self.productID = productID
        self.fact = fact
        self.impact = impact
        self.maximumResponseBytes = maximumResponseBytes
    }

    public func collect(since: Date, now: Date) async throws -> IngestionBatch {
        var request = URLRequest(url: documentURL)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadRevalidatingCacheData
        request.setValue(
            "IWantMonitor/1.0 (personal local product monitor)",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NetworkSourceError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw NetworkSourceError.httpStatus(http.statusCode)
        }
        guard data.count <= maximumResponseBytes else {
            throw NetworkSourceError.responseTooLarge(data.count)
        }
        guard let modifiedValue = http.value(forHTTPHeaderField: "Last-Modified"),
              let modifiedAt = FeedDateParser.parse(modifiedValue)
        else {
            throw NetworkSourceError.invalidFeed("官方文档缺少 Last-Modified")
        }

        guard modifiedAt >= max(since, now.addingTimeInterval(-7 * 86_400)),
              modifiedAt <= now.addingTimeInterval(5 * 60)
        else {
            return IngestionBatch(sourceSuccesses: [id])
        }
        let fingerprint = StableFingerprint.make([
            id,
            String(data.count),
            StableFingerprint.make(data)
        ])
        let identity = StableFingerprint.make([id, documentURL.absoluteString])
        let evidence = SourceEvidence(
            id: "evidence-\(identity)",
            title: fact,
            publisher: publisher,
            sourceURL: documentURL,
            originalPublishedAt: modifiedAt,
            fetchedAt: now,
            grade: .a,
            kind: .firstPartyDocument,
            independentSourceKey: id
        )
        return IngestionBatch(
            updates: [
                ProductUpdate(
                    id: "document-\(identity)",
                    productID: productID,
                    fact: fact,
                    impact: impact,
                    isRumor: false,
                    evidence: [evidence],
                    firstObservedAt: now,
                    lastObservedAt: now,
                    contentFingerprint: fingerprint
                )
            ],
            sourceSuccesses: [id]
        )
    }
}

private final class FeedXMLDelegate: NSObject, XMLParserDelegate {
    private struct Draft {
        var id = ""
        var title = ""
        var summary = ""
        var link = ""
        var published = ""
    }

    let baseURL: URL
    var items: [FeedItem] = []
    private var draft: Draft?
    private var currentElement = ""
    private var currentText = ""

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = (qName ?? elementName).lowercased()
        if name == "item" || name == "entry" {
            draft = Draft()
        }
        guard draft != nil else { return }
        currentElement = name
        currentText = ""
        if name == "link", let href = attributeDict["href"], !href.isEmpty {
            draft?.link = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard draft != nil else { return }
        currentText += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard draft != nil, let value = String(data: CDATABlock, encoding: .utf8) else {
            return
        }
        currentText += value
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = (qName ?? elementName).lowercased()
        guard var value = draft else { return }
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        switch name {
        case "guid", "id":
            if value.id.isEmpty { value.id = text }
        case "title":
            if value.title.isEmpty { value.title = text.cleanedFeedText }
        case "description", "summary", "content", "content:encoded":
            if text.count > value.summary.count { value.summary = text.cleanedFeedText }
        case "link":
            if value.link.isEmpty { value.link = text }
        case "pubdate", "published", "updated", "dc:date":
            if value.published.isEmpty { value.published = text }
        default:
            break
        }
        draft = value

        if name == "item" || name == "entry" {
            if let item = makeItem(value) {
                items.append(item)
            }
            draft = nil
        }
        currentElement = ""
        currentText = ""
    }

    private func makeItem(_ draft: Draft) -> FeedItem? {
        guard !draft.title.isEmpty,
              let url = URL(string: draft.link, relativeTo: baseURL)?.absoluteURL,
              let publishedAt = FeedDateParser.parse(draft.published)
        else {
            return nil
        }
        return FeedItem(
            id: draft.id.isEmpty ? url.absoluteString : draft.id,
            title: draft.title,
            summary: draft.summary,
            url: url,
            publishedAt: publishedAt
        )
    }
}

private enum FeedDateParser {
    static func parse(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: trimmed) { return date }

        for format in [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd",
            "yyyy/MM/dd"
        ] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }
}

private extension ProductMatchRule {
    func matches(_ normalizedText: String) -> Bool {
        let excluded = excludedTerms.contains {
            normalizedText.contains($0.normalizedForSourceMatching)
        }
        guard !excluded else { return false }
        return terms.contains {
            normalizedText.contains($0.normalizedForSourceMatching)
        }
    }
}

private extension String {
    var normalizedForSourceMatching: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(
                of: #"\s+"#,
                with: " ",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var cleanedFeedText: String {
        replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(
                of: #"\s+"#,
                with: " ",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var decodedHTMLEntities: String {
        replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
    }
}
