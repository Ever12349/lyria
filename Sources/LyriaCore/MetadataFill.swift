import Foundation

public enum MetadataField: String, Equatable, Sendable, Hashable {
    case album
    case year
}

public struct MetadataDifference: Equatable, Sendable, Hashable, Identifiable {
    public var field: MetadataField
    public var local: String
    public var online: String

    public var id: String { field.rawValue }

    public init(field: MetadataField, local: String, online: String) {
        self.field = field
        self.local = local
        self.online = online
    }
}

public enum MetadataIgnoreScope: Equatable, Sendable, Hashable {
    case album(String)
    case track(String)

    public var kind: String {
        switch self {
        case .album: return "album"
        case .track: return "track"
        }
    }

    public var id: String {
        switch self {
        case .album(let id), .track(let id): return id
        }
    }

    public init?(kind: String, id: String) {
        guard !id.isEmpty else { return nil }
        switch kind {
        case "album": self = .album(id)
        case "track": self = .track(id)
        default: return nil
        }
    }
}

public struct MetadataIgnore: Equatable, Sendable, Hashable {
    public var scope: MetadataIgnoreScope
    public var field: MetadataField
    public var local: String
    public var online: String

    public init(scope: MetadataIgnoreScope, field: MetadataField, local: String, online: String) {
        self.scope = scope
        self.field = field
        self.local = local
        self.online = online
    }
}

/// One local track plus the online match used to fill blanks and mark differences.
public struct MetadataView: Equatable, Sendable, Identifiable {
    public var trackID: String
    public var albumID: String?
    public var displayedAlbum: String
    public var displayedYear: Int
    public var onlineAlbum: String?
    public var onlineYear: Int?
    public var ambiguous: Bool

    public var id: String { trackID }

    public init(
        trackID: String,
        albumID: String?,
        displayedAlbum: String,
        displayedYear: Int,
        onlineAlbum: String?,
        onlineYear: Int?,
        ambiguous: Bool
    ) {
        self.trackID = trackID
        self.albumID = albumID
        self.displayedAlbum = displayedAlbum
        self.displayedYear = displayedYear
        self.onlineAlbum = onlineAlbum
        self.onlineYear = onlineYear
        self.ambiguous = ambiguous
    }
}

/// Values stored apart from the file tag so a rescan can merge them back.
public struct MetadataStored: Equatable, Sendable {
    public var filledAlbum: String?
    public var filledYear: Int?
    public var chosenAlbum: String?
    /// File-tag album this choice replaced. A later different file tag wins.
    public var chosenAlbumOver: String?
    public var chosenYear: Int?
    public var chosenYearOver: Int?

    public init(
        filledAlbum: String? = nil,
        filledYear: Int? = nil,
        chosenAlbum: String? = nil,
        chosenAlbumOver: String? = nil,
        chosenYear: Int? = nil,
        chosenYearOver: Int? = nil
    ) {
        self.filledAlbum = filledAlbum
        self.filledYear = filledYear
        self.chosenAlbum = chosenAlbum
        self.chosenAlbumOver = chosenAlbumOver
        self.chosenYear = chosenYear
        self.chosenYearOver = chosenYearOver
    }
}

public struct MetadataMerge: Equatable, Sendable {
    public var album: String
    public var year: Int
    public var albumID: String?
    /// Choices cleared when the file tag moved to a new non-empty value.
    public var stored: MetadataStored

    public init(album: String, year: Int, albumID: String?, stored: MetadataStored) {
        self.album = album
        self.year = year
        self.albumID = albumID
        self.stored = stored
    }
}

public struct ReleaseCandidate: Equatable, Sendable {
    public var mbid: String
    public var title: String
    public var artist: String
    public var year: Int
    public var score: Int

    public init(mbid: String, title: String, artist: String, year: Int, score: Int) {
        self.mbid = mbid
        self.title = title
        self.artist = artist
        self.year = year
        self.score = score
    }
}

public enum ReleaseDecision: Equatable, Sendable {
    case none
    case ambiguous
    case matched(ReleaseCandidate)
}

public struct MetadataWrite: Equatable, Sendable {
    public var trackID: String
    public var field: MetadataField
    public var online: String

    public init(trackID: String, field: MetadataField, online: String) {
        self.trackID = trackID
        self.field = field
        self.online = online
    }
}

/// Comparison, silent fill, ignore memory, and album-wide apply. The UI only draws the dot and the dialog.
public enum MetadataFill {
    public static let minimumScore = 80
    /// Another release this close, with a different album or year, is not safe to pick.
    public static let ambiguityWindow = 10

    public static func scope(albumID: String?, trackID: String) -> MetadataIgnoreScope {
        if let albumID, !albumID.isEmpty { return .album(albumID) }
        return .track(trackID)
    }

    /// File tag wins when it has a value. A stored fill is used only while that tag is empty.
    /// An explicit choice wins until the file tag changes to a different non-empty value.
    /// Year 0 is empty.
    public static func merge(fileAlbum: String, fileYear: Int, stored: MetadataStored) -> MetadataMerge {
        var stored = stored
        let album = resolvedAlbum(fileAlbum: fileAlbum, stored: &stored)
        let year = resolvedYear(fileYear: fileYear, stored: &stored)
        let identity = EntityID.decide(title: "", artist: "", album: album)
        return MetadataMerge(
            album: identity.normalizedAlbum,
            year: year,
            albumID: identity.albumID,
            stored: stored
        )
    }

    /// Silent fill for blank file tags. Never replaces a present album name, year, or cover.
    public static func silentFill(fileAlbum: String, fileYear: Int, match: ReleaseCandidate) -> (album: String?, year: Int?) {
        let normalized = EntityID.decide(title: "", artist: "", album: match.title).normalizedAlbum
        let album: String? = fileAlbum.isEmpty && !normalized.isEmpty ? normalized : nil
        let year: Int? = fileYear == 0 && match.year != 0 ? match.year : nil
        return (album, year)
    }

    public static func decide(artist: String, candidates: [ReleaseCandidate]) -> ReleaseDecision {
        let ranked = candidates
            .filter { $0.score >= minimumScore && !$0.mbid.isEmpty && !normalized($0.title).isEmpty }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.mbid < rhs.mbid
            }
        guard let best = ranked.first else { return .none }
        let bestTitle = normalized(best.title)
        let rivals = ranked.filter { candidate in
            guard best.score - candidate.score <= ambiguityWindow else { return false }
            if normalized(candidate.title) != bestTitle { return true }
            return candidate.year != 0 && best.year != 0 && candidate.year != best.year
        }
        if !rivals.isEmpty { return .ambiguous }
        if !artistAgrees(local: artist, remote: best.artist) { return .none }
        var chosen = best
        if chosen.year == 0 {
            if let withYear = ranked.first(where: { normalized($0.title) == bestTitle && $0.year != 0 }) {
                chosen = ReleaseCandidate(
                    mbid: chosen.mbid,
                    title: chosen.title,
                    artist: chosen.artist,
                    year: withYear.year,
                    score: chosen.score
                )
            }
        }
        let title = EntityID.decide(title: "", artist: "", album: chosen.title).normalizedAlbum
        chosen = ReleaseCandidate(
            mbid: chosen.mbid,
            title: title,
            artist: NameNormalizer.normalize(chosen.artist).text,
            year: chosen.year,
            score: chosen.score
        )
        return .matched(chosen)
    }

    /// Album name and year only. Empty local values are fills, not marks. An unclear match marks nothing.
    /// Covers are never compared.
    public static func differences(_ view: MetadataView) -> [MetadataDifference] {
        if view.ambiguous { return [] }
        var items: [MetadataDifference] = []
        if let online = view.onlineAlbum {
            let local = normalized(view.displayedAlbum)
            let remote = normalized(online)
            if !local.isEmpty, !remote.isEmpty, !sameText(local, remote) {
                items.append(MetadataDifference(field: .album, local: view.displayedAlbum, online: online))
            }
        }
        if let onlineYear = view.onlineYear, view.displayedYear != 0, onlineYear != 0, view.displayedYear != onlineYear {
            items.append(MetadataDifference(
                field: .year,
                local: String(view.displayedYear),
                online: String(onlineYear)
            ))
        }
        return items
    }

    public static func visibleDifferences(_ view: MetadataView, ignores: Set<MetadataIgnore>) -> [MetadataDifference] {
        let scope = scope(albumID: view.albumID, trackID: view.trackID)
        return differences(view).filter { difference in
            !ignores.contains(MetadataIgnore(
                scope: scope,
                field: difference.field,
                local: difference.local,
                online: difference.online
            ))
        }
    }

    public static func marks(views: [MetadataView], ignores: [MetadataIgnore]) -> [String: [MetadataDifference]] {
        let ignored = Set(ignores)
        var result: [String: [MetadataDifference]] = [:]
        for view in views {
            let visible = visibleDifferences(view, ignores: ignored)
            if !visible.isEmpty {
                result[view.trackID] = visible
            }
        }
        return result
    }

    /// One ignore per remaining difference. An album scope covers every track in that album,
    /// including tracks added later with the same pair. No album means this track only.
    public static func ignores(forDismissing trackID: String, views: [MetadataView], existing: [MetadataIgnore]) -> [MetadataIgnore] {
        guard let view = views.first(where: { $0.trackID == trackID }) else { return [] }
        let scope = scope(albumID: view.albumID, trackID: view.trackID)
        return visibleDifferences(view, ignores: Set(existing)).map { difference in
            MetadataIgnore(scope: scope, field: difference.field, local: difference.local, online: difference.online)
        }
    }

    /// Tracks in the same local album that still show this exact pair. No album applies to this track only.
    public static func cohort(trackID: String, difference: MetadataDifference, views: [MetadataView], ignores: [MetadataIgnore]) -> [String] {
        guard let seed = views.first(where: { $0.trackID == trackID }) else { return [] }
        let ignored = Set(ignores)
        guard let albumID = seed.albumID, !albumID.isEmpty else {
            let visible = visibleDifferences(seed, ignores: ignored)
            return visible.contains(difference) ? [trackID] : []
        }
        return views.compactMap { view in
            guard view.albumID == albumID else { return nil }
            let visible = visibleDifferences(view, ignores: ignored)
            return visible.contains(difference) ? view.trackID : nil
        }
    }

    public static func writes(
        applying difference: MetadataDifference,
        on trackID: String,
        views: [MetadataView],
        ignores: [MetadataIgnore]
    ) -> [MetadataWrite] {
        cohort(trackID: trackID, difference: difference, views: views, ignores: ignores).map { id in
            MetadataWrite(trackID: id, field: difference.field, online: difference.online)
        }
    }

    private static func resolvedAlbum(fileAlbum: String, stored: inout MetadataStored) -> String {
        if let chosen = nonempty(stored.chosenAlbum) {
            let basis = stored.chosenAlbumOver ?? ""
            if fileAlbum.isEmpty || sameText(normalized(fileAlbum), normalized(basis)) {
                return chosen
            }
            stored.chosenAlbum = nil
            stored.chosenAlbumOver = nil
            return fileAlbum
        }
        if !fileAlbum.isEmpty { return fileAlbum }
        return nonempty(stored.filledAlbum) ?? ""
    }

    private static func resolvedYear(fileYear: Int, stored: inout MetadataStored) -> Int {
        if let chosen = stored.chosenYear, chosen != 0 {
            let basis = stored.chosenYearOver ?? 0
            if fileYear == 0 || fileYear == basis {
                return chosen
            }
            stored.chosenYear = nil
            stored.chosenYearOver = nil
            return fileYear
        }
        if fileYear != 0 { return fileYear }
        if let filled = stored.filledYear, filled != 0 { return filled }
        return 0
    }

    private static func artistAgrees(local: String, remote: String) -> Bool {
        let left = normalized(local).lowercased()
        let right = normalized(remote).lowercased()
        if left.isEmpty || right.isEmpty { return true }
        if left == right { return true }
        return right.contains(left) || left.contains(right)
    }

    private static func normalized(_ text: String) -> String {
        NameNormalizer.normalize(text).text
    }

    private static func sameText(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private static func nonempty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}
