import CryptoKit
import Foundation
import LyriaCore

/// MusicBrainz, Cover Art Archive, and ListenBrainz. MusicBrainz and cover requests share one pace.
actor MusicBrainzClient {
    private var pacer = MusicBrainzRequest.Pacer()
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        return URLSession(configuration: configuration)
    }()

    func searchRecordings(title: String, artist: String, album: String) async throws -> [ReleaseCandidate] {
        var parts = ["recording:\"\(Self.escape(title))\"", "artist:\"\(Self.escape(artist))\""]
        if !album.isEmpty {
            parts.append("release:\"\(Self.escape(album))\"")
        }
        let url = try Self.url(
            "https://musicbrainz.org/ws/2/recording",
            ["query": parts.joined(separator: " AND "), "fmt": "json", "limit": "8"]
        )
        let data = try await fetch(url, accept: "application/json", paced: true)
        return MusicBrainzParse.recordingCandidates(data)
    }

    func searchReleases(query: String) async throws -> [CatalogRelease] {
        try await releaseSearch(query: query, limit: 12, offset: 0).releases
    }

    func releasePage(forGenre name: String, offset: Int, limit: Int = CatalogPaging.pageSize) async throws -> CatalogReleasePage {
        guard let query = CatalogGenres.releaseQuery(for: name) else {
            return CatalogReleasePage(releases: [], total: 0, offset: offset)
        }
        return try await releaseSearch(query: query, limit: limit, offset: offset)
    }

    private func releaseSearch(query: String, limit: Int, offset: Int) async throws -> CatalogReleasePage {
        let url = try Self.url(
            "https://musicbrainz.org/ws/2/release",
            [
                "query": query,
                "fmt": "json",
                "limit": String(limit),
                "offset": String(offset),
            ]
        )
        let data = try await fetch(url, accept: "application/json", paced: true)
        return MusicBrainzParse.releasePage(data)
    }

    func popularReleases(count: Int = CatalogDay.popularPool) async throws -> [CatalogRelease] {
        let url = try Self.url(
            "https://api.listenbrainz.org/1/stats/sitewide/releases",
            ["count": String(count), "range": "all_time"]
        )
        let data = try await fetch(url, accept: "application/json", paced: false)
        return MusicBrainzParse.popularReleases(data)
    }

    func releaseDetail(mbid: String) async throws -> CatalogRelease? {
        let url = try Self.url(
            "https://musicbrainz.org/ws/2/release/\(mbid)",
            ["inc": "artists+recordings+genres", "fmt": "json"]
        )
        let data = try await fetch(url, accept: "application/json", paced: true)
        return MusicBrainzParse.releaseDetail(data)
    }

    /// Nil when the release has no front cover.
    func coverData(mbid: String) async throws -> Data? {
        let url = URL(string: "https://coverartarchive.org/release/\(mbid)/front-250")!
        return try await fetch(url, accept: "image/jpeg", paced: true, allowNotFound: true)
    }

    private func fetch(_ url: URL, accept: String, paced: Bool, allowNotFound: Bool = false) async throws -> Data {
        if paced {
            let delay = pacer.schedule(now: Date())
            if delay > 0 {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
        let data = try await send(url, accept: accept, allowNotFound: allowNotFound)
        guard let challenge = GatewayPage.challenge(in: data) else {
            if GatewayPage.isBrowserCheck(data) { throw URLError(.badServerResponse) }
            return data
        }
        try await submit(challenge, returningTo: url)
        let cleared = try await send(url, accept: accept, allowNotFound: allowNotFound)
        if GatewayPage.isBrowserCheck(cleared) { throw URLError(.badServerResponse) }
        return cleared
    }

    /// Solve the page's SHA-256 puzzle and post it. The session keeps the clearance cookie.
    private func submit(_ challenge: GatewayChallenge, returningTo url: URL) async throws {
        let nonce = await Task.detached(priority: .userInitiated) {
            GatewayProof.nonce(token: challenge.token, difficulty: challenge.difficulty)
        }.value
        guard let nonce else { throw URLError(.cannotParseResponse) }
        guard var verify = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        verify.path = "/__meb_verify"
        verify.query = nil
        guard let verifyURL = verify.url else { throw URLError(.badURL) }
        var fields = URLComponents()
        let returnPath = url.path + (url.query.map { "?\($0)" } ?? "")
        fields.queryItems = [
            URLQueryItem(name: "c", value: challenge.token),
            URLQueryItem(name: "t", value: challenge.issuedAt),
            URLQueryItem(name: "n", value: String(nonce)),
            URLQueryItem(name: "r", value: returnPath),
            URLQueryItem(name: "d", value: String(challenge.difficulty)),
        ]
        guard let body = fields.percentEncodedQuery?.data(using: .utf8) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: verifyURL)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(MusicBrainzRequest.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        if GatewayPage.isBrowserCheck(data), GatewayPage.challenge(in: data) != nil {
            throw URLError(.badServerResponse)
        }
    }

    private func send(_ url: URL, accept: String, allowNotFound: Bool) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(MusicBrainzRequest.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if allowNotFound, http.statusCode == 404 { return Data() }
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return data
    }

    private static func url(_ raw: String, _ items: [String: String]) throws -> URL {
        guard var components = URLComponents(string: raw) else { throw URLError(.badURL) }
        components.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw URLError(.badURL) }
        return url
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

enum GatewayProof {
    /// Nonce `n` such that SHA-256(`token` + decimal `n`) has `difficulty` leading zero hex digits.
    static func nonce(token: String, difficulty: Int) -> Int? {
        guard difficulty > 0, difficulty <= 8 else { return nil }
        let limit = 8_000_000
        var n = 0
        while n < limit {
            let digest = SHA256.hash(data: Data((token + String(n)).utf8))
            if GatewayPage.digestMeetsDifficulty(digest, difficulty: difficulty) {
                return n
            }
            n += 1
        }
        return nil
    }
}
