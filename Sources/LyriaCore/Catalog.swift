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
    /// Prepared genres. 「全部」 stays first and is not a MusicBrainz query.
    /// Extra names are included only after `tag:"…" AND status:official` returned releases.
    public static let catalog: [CatalogGenre] = [
        CatalogGenre(name: all, tag: nil),
        CatalogGenre(name: "流行", tag: "pop"),
        CatalogGenre(name: "华语流行", tag: "mandopop"),
        CatalogGenre(name: "粤语流行", tag: "cantopop"),
        CatalogGenre(name: "韩语流行", tag: "k-pop"),
        CatalogGenre(name: "日本流行", tag: "j-pop"),
        CatalogGenre(name: "城市流行", tag: "city pop"),
        CatalogGenre(name: "摇滚", tag: "rock"),
        CatalogGenre(name: "另类摇滚", tag: "alternative rock"),
        CatalogGenre(name: "独立摇滚", tag: "indie rock"),
        CatalogGenre(name: "硬摇滚", tag: "hard rock"),
        CatalogGenre(name: "前卫摇滚", tag: "progressive rock"),
        CatalogGenre(name: "迷幻摇滚", tag: "psychedelic rock"),
        CatalogGenre(name: "后摇", tag: "post-rock"),
        CatalogGenre(name: "车库摇滚", tag: "garage rock"),
        CatalogGenre(name: "经典摇滚", tag: "classic rock"),
        CatalogGenre(name: "日本摇滚", tag: "j-rock"),
        CatalogGenre(name: "电子", tag: "electronic"),
        CatalogGenre(name: "浩室", tag: "house"),
        CatalogGenre(name: "科技舞曲", tag: "techno"),
        CatalogGenre(name: "迷幻舞曲", tag: "trance"),
        CatalogGenre(name: "氛围", tag: "ambient"),
        CatalogGenre(name: "鼓打贝斯", tag: "drum and bass"),
        CatalogGenre(name: "回响贝斯", tag: "dubstep"),
        CatalogGenre(name: "合成器流行", tag: "synth-pop"),
        CatalogGenre(name: "迪斯科", tag: "disco"),
        CatalogGenre(name: "嘻哈", tag: "hip hop"),
        CatalogGenre(name: "陷阱", tag: "trap"),
        CatalogGenre(name: "爵士", tag: "jazz"),
        CatalogGenre(name: "古典", tag: "classical"),
        CatalogGenre(name: "歌剧", tag: "opera"),
        CatalogGenre(name: "民谣", tag: "folk"),
        CatalogGenre(name: "唱作人", tag: "singer-songwriter"),
        CatalogGenre(name: "金属", tag: "metal"),
        CatalogGenre(name: "重金属", tag: "heavy metal"),
        CatalogGenre(name: "死亡金属", tag: "death metal"),
        CatalogGenre(name: "黑金属", tag: "black metal"),
        CatalogGenre(name: "金属核", tag: "metalcore"),
        CatalogGenre(name: "R&B", tag: "r&b"),
        CatalogGenre(name: "灵魂", tag: "soul"),
        CatalogGenre(name: "放克", tag: "funk"),
        CatalogGenre(name: "布鲁斯", tag: "blues"),
        CatalogGenre(name: "乡村", tag: "country"),
        CatalogGenre(name: "朋克", tag: "punk"),
        CatalogGenre(name: "流行朋克", tag: "pop punk"),
        CatalogGenre(name: "后朋克", tag: "post-punk"),
        CatalogGenre(name: "新浪潮", tag: "new wave"),
        CatalogGenre(name: "垃圾摇滚", tag: "grunge"),
        CatalogGenre(name: "瞪鞋", tag: "shoegaze"),
        CatalogGenre(name: "雷鬼", tag: "reggae"),
        CatalogGenre(name: "斯卡", tag: "ska"),
        CatalogGenre(name: "原声", tag: "soundtrack"),
        CatalogGenre(name: "拉丁", tag: "latin"),
        CatalogGenre(name: "实验", tag: "experimental"),
        CatalogGenre(name: "工业", tag: "industrial"),
    ]

    public static func releaseQuery(for name: String) -> String? {
        guard let tag = catalog.first(where: { $0.name == name })?.tag, !tag.isEmpty else { return nil }
        return "tag:\"\(tag)\" AND status:official"
    }

    /// Chinese name for a MusicBrainz genre or tag, when the prepared catalog has it.
    public static func chipName(forTag tag: String) -> String? {
        let key = normalizedTag(tag)
        return catalog.first { genre in
            guard let tag = genre.tag else { return false }
            return normalizedTag(tag) == key
        }?.name
    }

    static func normalizedTag(_ tag: String) -> String {
        tag.lowercased().replacingOccurrences(of: "-", with: " ")
    }
}

/// Which prepared genres are on the chip row, and which of those the homepage prefetches.
public enum CatalogGenreSelection {
    /// `nil` is the prepared order. An empty array means every removable genre is hidden.
    public static func visibleNames(stored: [String]?) -> [String] {
        let allowed = CatalogGenres.catalog.map(\.name).filter { $0 != CatalogGenres.all }
        let allowedSet = Set(allowed)
        let source = stored ?? allowed
        var seen = Set<String>()
        return source.filter { allowedSet.contains($0) && seen.insert($0).inserted }
    }

    /// Chip row. 「全部」 is always first and is not stored in the preference.
    public static func row(stored: [String]?) -> [CatalogGenre] {
        let byName = Dictionary(uniqueKeysWithValues: CatalogGenres.catalog.map { ($0.name, $0) })
        return ([CatalogGenres.all] + visibleNames(stored: stored)).compactMap { byName[$0] }
    }

    /// Homepage shelves follow the chip row, skipping 「全部」, in the saved order.
    public static func homeNames(among visible: [String]) -> [String] {
        visible.filter { $0 != CatalogGenres.all }
    }
}

/// One editor row. Checked rows stay ahead of hidden ones, in chip order.
public struct CatalogGenreDraft: Equatable, Sendable, Identifiable {
    public var name: String
    public var shown: Bool

    public var id: String { name }

    public init(name: String, shown: Bool) {
        self.name = name
        self.shown = shown
    }
}

public extension CatalogGenreSelection {
    /// Checked genres in the saved order, then hidden genres in prepared order.
    static func editorRows(visibleNames: [String]) -> [CatalogGenreDraft] {
        let shown = Self.visibleNames(stored: visibleNames)
        let shownSet = Set(shown)
        let hidden = CatalogGenres.catalog.map(\.name).filter { $0 != CatalogGenres.all && !shownSet.contains($0) }
        return shown.map { CatalogGenreDraft(name: $0, shown: true) }
            + hidden.map { CatalogGenreDraft(name: $0, shown: false) }
    }

    /// Chip order is the relative order of checked rows. Hidden rows return to prepared order.
    static func normalized(_ rows: [CatalogGenreDraft]) -> [CatalogGenreDraft] {
        let shown = rows.filter(\.shown).map(\.name)
        return editorRows(visibleNames: shown)
    }

    /// Checking a genre appends it to the chip order. Unchecking hides it.
    static func settingShown(_ shown: Bool, name: String, in rows: [CatalogGenreDraft]) -> [CatalogGenreDraft] {
        var next = rows
        guard let index = next.firstIndex(where: { $0.name == name }) else { return normalized(next) }
        next[index].shown = shown
        if shown {
            let row = next.remove(at: index)
            let insertAt = next.lastIndex(where: \.shown).map { $0 + 1 } ?? 0
            next.insert(row, at: insertAt)
        }
        return normalized(next)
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

public enum CatalogPaging {
    /// Albums asked for on each genre page.
    public static let pageSize = 24

    /// The offset for the following page. A reported total clamps the last page.
    public static func nextOffset(after offset: Int, total: Int) -> Int {
        let next = offset + pageSize
        guard total > 0 else { return next }
        return min(next, total)
    }

    /// `total == nil` means the server has not reported a count yet, so another page is still allowed.
    public static func hasMore(nextOffset: Int, total: Int?) -> Bool {
        guard let total else { return true }
        return total > nextOffset
    }
}

public struct CatalogDaySlice: Equatable, Sendable {
    public var offset: Int
    public var count: Int
    public var nextOffset: Int
    public var wrapped: Bool

    public init(offset: Int, count: Int, nextOffset: Int, wrapped: Bool) {
        self.offset = offset
        self.count = count
        self.nextOffset = nextOffset
        self.wrapped = wrapped
    }
}

public enum CatalogDay {
    /// ListenBrainz rows fetched before the daily chart keeps five of them.
    public static let popularPool = 100
    public static let popularCount = 5
    /// MusicBrainz refuses a search once `offset + limit` passes this. The daily circle stays inside it.
    public static let searchSpan = 500

    /// How many search rows can actually be paged. A larger reported total is not reachable.
    public static func span(forTotal total: Int) -> Int {
        guard total > 0 else { return 0 }
        return min(total, searchSpan)
    }

    public static func stamp(from date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Stable for one local day and one genre. The next day starts somewhere else in the same result set.
    public static func startOffset(name: String, day: String, total: Int) -> Int {
        guard total > 1 else { return 0 }
        return Int(mix(name + "\n" + day) % UInt64(total))
    }

    /// The next window on a circle that began at `startOffset`. `nil` means the circle is finished.
    public static func slice(nextOffset: Int, startOffset: Int, total: Int, limit: Int, wrapped: Bool) -> CatalogDaySlice? {
        guard total > 0, limit > 0, startOffset >= 0, startOffset < total else { return nil }
        if wrapped {
            guard nextOffset < startOffset else { return nil }
            let count = min(limit, startOffset - nextOffset)
            guard count > 0 else { return nil }
            return CatalogDaySlice(offset: nextOffset, count: count, nextOffset: nextOffset + count, wrapped: true)
        }
        guard nextOffset < total else { return nil }
        let count = min(limit, total - nextOffset)
        guard count > 0 else { return nil }
        let end = nextOffset + count
        if end >= total {
            return CatalogDaySlice(offset: nextOffset, count: count, nextOffset: 0, wrapped: true)
        }
        return CatalogDaySlice(offset: nextOffset, count: count, nextOffset: end, wrapped: false)
    }

    public static func hasMore(nextOffset: Int, startOffset: Int, total: Int?, wrapped: Bool) -> Bool {
        guard let total else { return true }
        guard total > 0 else { return false }
        if wrapped { return nextOffset < startOffset }
        return nextOffset < total
    }

    /// Distinct indexes, stable for `seed`. Order is the daily shuffle, not rank order.
    public static func sampleIndexes(count: Int, take: Int, seed: String) -> [Int] {
        guard count > 0, take > 0 else { return [] }
        var indexes = Array(0..<count)
        var state = mix(seed)
        let n = min(take, count)
        for index in 0..<n {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let span = count - index
            let swap = index + Int(state % UInt64(span))
            indexes.swapAt(index, swap)
        }
        return Array(indexes.prefix(n))
    }

    private static func mix(_ text: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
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
