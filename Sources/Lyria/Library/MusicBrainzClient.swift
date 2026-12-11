import Foundation
import LyriaCore

/// MusicBrainz, Cover Art Archive, and ListenBrainz. MusicBrainz and cover requests share one pace.
actor MusicBrainzClient {
    private var pacer = MusicBrainzRequest.Pacer()
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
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
        let url = try Self.url(
            "https://musicbrainz.org/ws/2/release",
            ["query": query, "fmt": "json", "limit": "12"]
        )
        let data = try await fetch(url, accept: "application/json", paced: true)
        return MusicBrainzParse.releases(data)
    }

    func releases(forGenre name: String) async throws -> [CatalogRelease] {
        guard let query = CatalogGenres.releaseQuery(for: name) else { return [] }
        return try await searchReleases(query: query)
    }

    func popularReleases() async throws -> [CatalogRelease] {
        let url = try Self.url(
            "https://api.listenbrainz.org/1/stats/sitewide/releases",
            ["count": "5", "range": "all_time"]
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
