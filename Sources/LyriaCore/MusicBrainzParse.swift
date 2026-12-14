import Foundation

public struct CatalogReleasePage: Equatable, Sendable {
    public var releases: [CatalogRelease]
    public var total: Int
    public var offset: Int

    public init(releases: [CatalogRelease], total: Int, offset: Int) {
        self.releases = releases
        self.total = total
        self.offset = offset
    }
}

public enum MusicBrainzParse {
    public static func recordingCandidates(_ data: Data) -> [ReleaseCandidate] {
        guard let root = jsonObject(data),
              let recordings = root["recordings"] as? [[String: Any]]
        else { return [] }
        return recordings.compactMap { recording in
            let score = int(recording["score"])
            guard let release = (recording["releases"] as? [[String: Any]])?.first else { return nil }
            guard let mbid = release["id"] as? String, !mbid.isEmpty else { return nil }
            let title = (release["title"] as? String) ?? (recording["title"] as? String) ?? ""
            let artist = artistCredit(release["artist-credit"]) ?? artistCredit(recording["artist-credit"]) ?? ""
            return ReleaseCandidate(
                mbid: mbid,
                title: title,
                artist: artist,
                year: YearParser.parse(release["date"] as? String),
                score: score
            )
        }
    }

    public static func releases(_ data: Data) -> [CatalogRelease] {
        releasePage(data).releases
    }

    /// `count` is the full search total. `offset` is the window this response started at.
    public static func releasePage(_ data: Data) -> CatalogReleasePage {
        guard let root = jsonObject(data) else {
            return CatalogReleasePage(releases: [], total: 0, offset: 0)
        }
        let rows = (root["releases"] as? [[String: Any]]) ?? []
        return CatalogReleasePage(
            releases: uniqueReleases(rows.compactMap(releaseSummary)),
            total: int(root["count"]),
            offset: int(root["offset"])
        )
    }

    public static func popularReleases(_ data: Data) -> [CatalogRelease] {
        guard let root = jsonObject(data) else { return [] }
        let payload = root["payload"] as? [String: Any]
        let rows = (payload?["releases"] as? [[String: Any]]) ?? (root["releases"] as? [[String: Any]]) ?? []
        return uniqueReleases(rows.compactMap { row in
            let mbid = (row["release_mbid"] as? String) ?? (row["release_mbid"] as? String) ?? ""
            guard !mbid.isEmpty else { return nil }
            let title = (row["release_name"] as? String) ?? ""
            guard !title.isEmpty else { return nil }
            let artist = (row["artist_name"] as? String) ?? ""
            return CatalogRelease(id: mbid, title: title, artist: artist, year: 0, genre: "")
        })
    }

    public static func releaseDetail(_ data: Data) -> CatalogRelease? {
        guard let root = jsonObject(data), let mbid = root["id"] as? String, !mbid.isEmpty else { return nil }
        let title = (root["title"] as? String) ?? ""
        guard !title.isEmpty else { return nil }
        let artist = artistCredit(root["artist-credit"]) ?? ""
        let genre = bestGenre(root["genres"] as? [[String: Any]]) ?? ""
        var tracks: [CatalogTrack] = []
        var position = 1
        for medium in (root["media"] as? [[String: Any]]) ?? [] {
            for track in (medium["tracks"] as? [[String: Any]]) ?? [] {
                let recording = track["recording"] as? [String: Any]
                let id = (track["id"] as? String) ?? (recording?["id"] as? String) ?? "\(mbid)-\(position)"
                let name = (track["title"] as? String) ?? (recording?["title"] as? String) ?? ""
                guard !name.isEmpty else { continue }
                let length = int(track["length"])
                tracks.append(CatalogTrack(id: id, title: name, lengthMs: length, position: position))
                position += 1
            }
        }
        return CatalogRelease(
            id: mbid,
            title: title,
            artist: artist,
            year: YearParser.parse(root["date"] as? String),
            genre: genre,
            tracks: tracks
        )
    }

    private static func releaseSummary(_ row: [String: Any]) -> CatalogRelease? {
        guard let mbid = row["id"] as? String, !mbid.isEmpty else { return nil }
        let title = (row["title"] as? String) ?? ""
        guard !title.isEmpty else { return nil }
        let artist = artistCredit(row["artist-credit"]) ?? ""
        let genre = bestGenre(row["genres"] as? [[String: Any]]) ?? ""
        return CatalogRelease(
            id: mbid,
            title: title,
            artist: artist,
            year: YearParser.parse(row["date"] as? String),
            genre: genre
        )
    }

    private static func uniqueReleases(_ releases: [CatalogRelease]) -> [CatalogRelease] {
        var seen = Set<String>()
        return releases.filter { seen.insert($0.id).inserted }
    }

    private static func bestGenre(_ genres: [[String: Any]]?) -> String? {
        guard let genres else { return nil }
        let ranked = genres.sorted { int($0["count"]) > int($1["count"]) }
        for genre in ranked {
            guard let name = genre["name"] as? String else { continue }
            if let chip = CatalogGenres.chipName(forTag: name) { return chip }
        }
        return nil
    }

    private static func artistCredit(_ value: Any?) -> String? {
        guard let credits = value as? [[String: Any]], !credits.isEmpty else { return nil }
        var text = ""
        for credit in credits {
            if let name = credit["name"] as? String, !name.isEmpty {
                text += name
            } else if let artist = credit["artist"] as? [String: Any], let name = artist["name"] as? String {
                text += name
            }
            if let join = credit["joinphrase"] as? String {
                text += join
            }
        }
        let trimmed = NameNormalizer.normalize(text).text
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func int(_ value: Any?) -> Int {
        if let number = value as? Int { return number }
        if let number = value as? Double { return Int(number) }
        if let text = value as? String, let number = Int(text) { return number }
        return 0
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
