import Foundation

/// Online catalog release. Playback stays on local files; this is display data.
public struct CatalogRelease: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public var year: Int
    public var genre: String
    public var coverPath: String?
    public var tracks: [CatalogTrack]

    public init(
        id: String,
        title: String,
        artist: String,
        year: Int = 0,
        genre: String = "",
        coverPath: String? = nil,
        tracks: [CatalogTrack] = []
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.year = year
        self.genre = genre
        self.coverPath = coverPath
        self.tracks = tracks
    }
}

public struct CatalogTrack: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var lengthMs: Int
    public var position: Int

    public init(id: String, title: String, lengthMs: Int, position: Int) {
        self.id = id
        self.title = title
        self.lengthMs = lengthMs
        self.position = position
    }
}

public struct CatalogGenre: Equatable, Sendable {
    public var name: String
    /// MusicBrainz tag. Nil for the homepage chip.
    public var tag: String?

    public init(name: String, tag: String?) {
        self.name = name
        self.tag = tag
    }
}

public enum CatalogGenres {
    public static let all = "全部"
    public static let chips: [CatalogGenre] = [
        CatalogGenre(name: all, tag: nil),
        CatalogGenre(name: "流行", tag: "pop"),
        CatalogGenre(name: "华语流行", tag: "mandopop"),
        CatalogGenre(name: "粤语流行", tag: "cantopop"),
        CatalogGenre(name: "摇滚", tag: "rock"),
        CatalogGenre(name: "电子", tag: "electronic"),
        CatalogGenre(name: "嘻哈", tag: "hip hop"),
        CatalogGenre(name: "爵士", tag: "jazz"),
        CatalogGenre(name: "古典", tag: "classical"),
        CatalogGenre(name: "民谣", tag: "folk"),
        CatalogGenre(name: "金属", tag: "metal"),
        CatalogGenre(name: "R&B", tag: "r&b"),
        CatalogGenre(name: "灵魂", tag: "soul"),
        CatalogGenre(name: "布鲁斯", tag: "blues"),
        CatalogGenre(name: "乡村", tag: "country"),
        CatalogGenre(name: "朋克", tag: "punk"),
    ]
    /// Homepage sections. Other chips load only when selected.
    public static let homeNames = ["流行", "华语流行", "摇滚", "电子", "嘻哈", "爵士"]

    public static func releaseQuery(for name: String) -> String? {
        guard let tag = chips.first(where: { $0.name == name })?.tag, !tag.isEmpty else { return nil }
        return "tag:\"\(tag)\" AND status:official"
    }

    /// Chinese chip for a MusicBrainz genre or tag, when it is one of ours.
    public static func chipName(forTag tag: String) -> String? {
        let key = tag.lowercased().replacingOccurrences(of: "-", with: " ")
        return chips.first { $0.tag?.lowercased() == key }?.name
    }
}

public enum CatalogSearch {
    /// The full-page empty state is only for a search that missed both groups.
    public static func showsEmptyState(localHits: Int, remoteHits: Int) -> Bool {
        localHits == 0 && remoteHits == 0
    }
}

public enum CatalogShelf {
    /// An empty shelf is a failed fetch, not a chart worth keeping for the TTL.
    public static func isFresh(count: Int, updatedAt: Int64, now: Int64, ttl: Int64) -> Bool {
        count > 0 && now >= updatedAt && now - updatedAt <= ttl
    }
}

/// The fields a MetaBrainz browser check asks the client to solve.
public struct GatewayChallenge: Equatable, Sendable {
    public var token: String
    public var issuedAt: String
    public var difficulty: Int

    public init(token: String, issuedAt: String, difficulty: Int) {
        self.token = token
        self.issuedAt = issuedAt
        self.difficulty = difficulty
    }
}

/// MetaBrainz sometimes answers HTTP 200 with an HTML proof-of-work page.
public enum GatewayPage {
    public static func isBrowserCheck(_ data: Data) -> Bool {
        guard let text = String(data: data.prefix(1600), encoding: .utf8) else { return false }
        guard text.contains("<!DOCTYPE html") || text.contains("<html") else { return false }
        return text.contains("__meb_verify") || text.contains("Verifying your browser")
    }

    /// `const c="…",t="…",d=5` from the check page. Nil when the body is not that page.
    public static func challenge(in data: Data) -> GatewayChallenge? {
        guard let text = String(data: data, encoding: .utf8),
              let expression = try? NSRegularExpression(
                pattern: #"const c="([0-9a-fA-F]+)",t="(\d+)",d=(\d+)"#
              )
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = expression.firstMatch(in: text, range: range),
              let tokenRange = Range(match.range(at: 1), in: text),
              let timeRange = Range(match.range(at: 2), in: text),
              let difficultyRange = Range(match.range(at: 3), in: text),
              let difficulty = Int(text[difficultyRange]),
              difficulty > 0
        else { return nil }
        return GatewayChallenge(
            token: String(text[tokenRange]),
            issuedAt: String(text[timeRange]),
            difficulty: difficulty
        )
    }

    /// The page accepts a digest whose leading hex digits are `difficulty` zeros.
    public static func digestMeetsDifficulty<S: Sequence>(_ digest: S, difficulty: Int) -> Bool where S.Element == UInt8 {
        guard difficulty > 0 else { return true }
        var remaining = difficulty
        var sawByte = false
        for byte in digest {
            sawByte = true
            if remaining >= 2 {
                if byte != 0 { return false }
                remaining -= 2
            } else if remaining == 1 {
                return byte < 16
            } else {
                return true
            }
        }
        return sawByte && remaining == 0
    }
}

public enum MusicBrainzRequest {
    public static let userAgent = "Lyria/1.0 (https://github.com/Ever12349/lyria)"
    /// MusicBrainz asks for about one request a second.
    public static let minimumInterval: TimeInterval = 1

    /// Sleep before the next request. The first call at `now` waits nothing.
    public struct Pacer: Equatable, Sendable {
        public var interval: TimeInterval
        public var next: Date

        public init(interval: TimeInterval = MusicBrainzRequest.minimumInterval, now: Date = .distantPast) {
            self.interval = interval
            self.next = now
        }

        public mutating func schedule(now: Date) -> TimeInterval {
            let sleep = max(0, next.timeIntervalSince(now))
            let start = now.addingTimeInterval(sleep)
            next = start.addingTimeInterval(interval)
            return sleep
        }
    }
}
