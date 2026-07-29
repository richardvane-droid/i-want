import Foundation

public struct RedditOAuthCredentials: Sendable {
    public static let clientIDAccount = "reddit-client-id"
    public static let clientSecretAccount = "reddit-client-secret"
    public static let refreshTokenAccount = "reddit-refresh-token"

    public var clientID: String
    public var clientSecret: String
    public var refreshToken: String

    public static let requiredAccounts = [
        clientIDAccount,
        clientSecretAccount,
        refreshTokenAccount
    ]

    public static func load(from vault: KeychainVault) throws -> RedditOAuthCredentials? {
        guard let clientID = try vault.string(account: clientIDAccount),
              let clientSecret = try vault.string(account: clientSecretAccount),
              let refreshToken = try vault.string(account: refreshTokenAccount),
              !clientID.isEmpty,
              !clientSecret.isEmpty,
              !refreshToken.isEmpty
        else {
            return nil
        }
        return RedditOAuthCredentials(
            clientID: clientID,
            clientSecret: clientSecret,
            refreshToken: refreshToken
        )
    }
}

public struct RedditCommunitySourceModule: SourceModule {
    public let id = "reddit-community"
    public let displayName = "Reddit Data API"
    private let credentials: RedditOAuthCredentials

    public init(credentials: RedditOAuthCredentials) {
        self.credentials = credentials
    }

    public func collect(since: Date, now: Date) async throws -> IngestionBatch {
        let token = try await accessToken()
        var discussions: [CommunityDiscussion] = []

        for rule in Self.rules {
            let posts = try await search(
                query: rule.query,
                token: token
            )
            for post in posts where post.createdAt >= since
                && post.createdAt <= now.addingTimeInterval(5 * 60) {
                let redditURL = URL(
                    string: "https://www.reddit.com\(post.permalink)"
                )!
                let outboundURL = URL(string: post.url)
                let hasOfficialLink = outboundURL.map(Self.isOfficialEvidenceURL) ?? false
                let evidence = SourceEvidence(
                    id: "reddit-evidence-\(post.id)",
                    title: post.title,
                    publisher: "Reddit / u/\(post.author)",
                    sourceURL: redditURL,
                    originalPublishedAt: post.createdAt,
                    fetchedAt: now,
                    grade: .c,
                    kind: .communityPost,
                    independentSourceKey: "reddit-\(post.id)"
                )
                let summaryBody = post.selfText
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let summary = summaryBody.isEmpty
                    ? post.title
                    : "\(post.title)：\(String(summaryBody.prefix(240)))"
                let scoreBand = post.score >= 50 ? "50+"
                    : post.score >= 10 ? "10+"
                    : post.score >= 3 ? "3+"
                    : "0-2"
                discussions.append(CommunityDiscussion(
                    id: "reddit-\(post.id)-\(rule.productID)",
                    productID: rule.productID,
                    title: post.title,
                    summary: summary,
                    source: evidence,
                    hasVerifiableEvidence: hasOfficialLink,
                    changesPurchaseDecision: hasOfficialLink,
                    discussionRising: post.score >= 10 || post.commentCount >= 5,
                    firstObservedAt: now,
                    lastObservedAt: now,
                    contentFingerprint: StableFingerprint.make([
                        post.id,
                        post.title,
                        post.selfText,
                        post.url,
                        scoreBand
                    ])
                ))
            }
        }
        return IngestionBatch(
            communityDiscussions: discussions,
            sourceSuccesses: [id]
        )
    }

    private func accessToken() async throws -> String {
        var request = URLRequest(
            url: URL(string: "https://www.reddit.com/api/v1/access_token")!
        )
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        let basic = Data(
            "\(credentials.clientID):\(credentials.clientSecret)".utf8
        ).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: credentials.refreshToken)
        ]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response: response, data: data)
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        guard !token.accessToken.isEmpty else {
            throw CommunitySourceError.invalidOAuthResponse
        }
        return token.accessToken
    }

    private func search(query: String, token: String) async throws -> [RedditPost] {
        var components = URLComponents(
            string: "https://oauth.reddit.com/search.json"
        )!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "sort", value: "new"),
            URLQueryItem(name: "t", value: "day"),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "raw_json", value: "1")
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 25
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response: response, data: data)
        let listing = try JSONDecoder().decode(RedditListing.self, from: data)
        return listing.data.children.map(\.data)
    }

    private static func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw NetworkSourceError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let detail = String(data: data.prefix(500), encoding: .utf8) ?? ""
            throw CommunitySourceError.httpStatus(http.statusCode, detail)
        }
    }

    private static func isOfficialEvidenceURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return officialHosts.contains {
            host == $0 || host.hasSuffix(".\($0)")
        }
    }

    private static let userAgent =
        "macOS:IWantMonitor:1.0 (personal local monitor; contact: local-user)"

    private static let officialHosts = [
        "apple.com",
        "google.com",
        "mi.com",
        "huawei.com",
        "starlink.com",
        "meta.com",
        "about.fb.com",
        "vala.life",
        "hkexnews.hk"
    ]

    private static let rules: [(productID: String, query: String)] = [
        ("xiaomi-smart-storage", "\"Xiaomi NAS\" OR \"Xiaomi smart storage\""),
        ("xiaomi-skynomad", "\"Xiaomi SkyNomad\" OR \"Xiaomi pop-up roof\""),
        ("vala-kcar", "\"VALA Kcar\""),
        ("starlink-mini", "\"Starlink Mini\""),
        ("apple-foldable", "\"foldable iPhone\" OR \"folding iPhone\""),
        ("huawei-trifold", "\"Huawei Mate XT\" OR \"Huawei Mate XTs\""),
        ("pixel-stand-2", "\"Pixel Stand 2\" OR \"Pixel Stand second generation\""),
        ("meta-rayban-display", "\"Meta Ray-Ban Display\" OR \"Meta Neural Band\""),
        ("apple-studio-display-xdr-2026", "\"Studio Display XDR\""),
        ("apple-pro-display-xdr", "\"Pro Display XDR\""),
        ("mac-pro-2013", "\"Mac Pro 2013\" OR \"trashcan Mac Pro\"")
    ]
}

public enum CommunitySourceError: LocalizedError {
    case invalidOAuthResponse
    case httpStatus(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalidOAuthResponse:
            "Reddit OAuth 返回中没有访问令牌"
        case let .httpStatus(status, detail):
            "Reddit API 返回 HTTP \(status)：\(detail)"
        }
    }
}

private struct TokenResponse: Decodable {
    var accessToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

private struct RedditListing: Decodable {
    struct ListingData: Decodable {
        struct Child: Decodable {
            var data: RedditPost
        }
        var children: [Child]
    }
    var data: ListingData
}

private struct RedditPost: Decodable {
    var id: String
    var title: String
    var selfText: String
    var url: String
    var permalink: String
    var createdUTC: Double
    var score: Int
    var commentCount: Int
    var author: String

    var createdAt: Date {
        Date(timeIntervalSince1970: createdUTC)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case selfText = "selftext"
        case url
        case permalink
        case createdUTC = "created_utc"
        case score
        case commentCount = "num_comments"
        case author
    }
}
