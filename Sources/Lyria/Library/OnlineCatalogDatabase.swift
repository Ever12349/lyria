import Foundation
import LyriaCore
import SQLite3

struct MetadataJob: Equatable, Sendable {
    var trackID: String
    var title: String
    var artist: String
    var tagAlbum: String
    var tagYear: Int
    var checked: Bool
    var onlineMBID: String?
}

struct MetadataSnapshot: Equatable, Sendable {
    var views: [MetadataView]
    var ignores: [MetadataIgnore]
}

extension LibraryDatabase {
    /// Re-merges a stored fill or choice after the file tags are written. No row means nothing to restore.
    func reapplyMetadata(trackID: String, fileAlbum: String, fileYear: Int) throws {
        guard var state = try loadState(trackID) else { return }
        let tagsChanged = state.tagAlbum != fileAlbum || state.tagYear != fileYear
        if tagsChanged {
            state.checked = false
            state.coverChecked = false
            state.onlineAlbum = nil
            state.onlineYear = nil
            state.onlineMBID = nil
            state.ambiguous = false
        }
        let merged = MetadataFill.merge(fileAlbum: fileAlbum, fileYear: fileYear, stored: state.stored)
        state.stored = merged.stored
        state.tagAlbum = fileAlbum
        state.tagYear = fileYear
        try upsertState(state)
        _ = try writeEffective(trackID: trackID, album: merged.album, year: merged.year, albumID: merged.albumID)
    }

    func nextMetadataJob(excluding: Set<String>) throws -> MetadataJob? {
        var sql = """
        SELECT t.id, t.title, t.artist_name,
               COALESCE(t.tag_album_name, t.album_name),
               COALESCE(t.tag_year, t.year),
               COALESCE(s.checked, 0),
               s.online_mbid
        FROM tracks t
        LEFT JOIN metadata_state s ON s.track_id = t.id
        WHERE t.missing = 0 AND t.icloud_offline = 0
          AND (
            s.track_id IS NULL
            OR s.checked = 0
            OR s.tag_album != COALESCE(t.tag_album_name, t.album_name)
            OR s.tag_year != COALESCE(t.tag_year, t.year)
            OR (
              s.checked = 1 AND s.ambiguous = 0 AND s.online_mbid IS NOT NULL AND s.cover_checked = 0
            )
          )
        """
        var values: [SQLValue] = []
        if !excluding.isEmpty {
            let marks = Array(repeating: "?", count: excluding.count).joined(separator: ",")
            sql += " AND t.id NOT IN (\(marks))"
            values.append(contentsOf: excluding.sorted().map(SQLValue.text))
        }
        sql += " ORDER BY t.added_at, t.id LIMIT 1"
        var job: MetadataJob?
        try connection.run(sql, values) { statement in
            job = MetadataJob(
                trackID: SQLiteConnection.text(statement, 0),
                title: SQLiteConnection.text(statement, 1),
                artist: SQLiteConnection.text(statement, 2),
                tagAlbum: SQLiteConnection.text(statement, 3),
                tagYear: Int(sqlite3_column_int64(statement, 4)),
                checked: sqlite3_column_int64(statement, 5) != 0,
                onlineMBID: SQLiteConnection.optionalText(statement, 6)
            )
        }
        return job
    }

    /// Writes the match and any silent fill. Returns true when the displayed album or year changed.
    func recordMetadata(trackID: String, fileAlbum: String, fileYear: Int, decision: ReleaseDecision) throws -> Bool {
        try connection.transaction {
            var state = try loadState(trackID) ?? MetadataState(trackID: trackID)
            state.tagAlbum = fileAlbum
            state.tagYear = fileYear
            state.checked = true
            state.ambiguous = false
            state.onlineAlbum = nil
            state.onlineYear = nil
            state.onlineMBID = nil
            switch decision {
            case .none:
                break
            case .ambiguous:
                state.ambiguous = true
            case .matched(let match):
                state.onlineAlbum = match.title
                state.onlineYear = match.year == 0 ? nil : match.year
                state.onlineMBID = match.mbid
                let fill = MetadataFill.silentFill(fileAlbum: fileAlbum, fileYear: fileYear, match: match)
                if let album = fill.album { state.stored.filledAlbum = album }
                if let year = fill.year { state.stored.filledYear = year }
            }
            let merged = MetadataFill.merge(fileAlbum: fileAlbum, fileYear: fileYear, stored: state.stored)
            state.stored = merged.stored
            try upsertState(state)
            return try writeEffective(trackID: trackID, album: merged.album, year: merged.year, albumID: merged.albumID)
        }
    }

    func noteCoverChecked(trackID: String, filled: Bool) throws {
        try connection.run(
            """
            UPDATE metadata_state
            SET cover_checked = 1, artwork_filled = CASE WHEN ? = 1 THEN 1 ELSE artwork_filled END
            WHERE track_id = ?
            """,
            [.int(filled ? 1 : 0), .text(trackID)]
        )
    }

    func applyMetadata(_ writes: [MetadataWrite]) throws {
        guard !writes.isEmpty else { return }
        try connection.transaction {
            for write in writes {
                guard var state = try loadState(write.trackID) else { continue }
                let tags = try fileTags(write.trackID)
                switch write.field {
                case .album:
                    let album = EntityID.decide(title: "", artist: "", album: write.online).normalizedAlbum
                    guard !album.isEmpty else { continue }
                    state.stored.chosenAlbum = album
                    state.stored.chosenAlbumOver = tags.album
                case .year:
                    guard let year = Int(write.online), year != 0 else { continue }
                    state.stored.chosenYear = year
                    state.stored.chosenYearOver = tags.year
                }
                let merged = MetadataFill.merge(fileAlbum: tags.album, fileYear: tags.year, stored: state.stored)
                state.stored = merged.stored
                try upsertState(state)
                _ = try writeEffective(trackID: write.trackID, album: merged.album, year: merged.year, albumID: merged.albumID)
            }
        }
    }

    func insertIgnores(_ ignores: [MetadataIgnore]) throws {
        guard !ignores.isEmpty else { return }
        try connection.transaction {
            for ignore in ignores {
                try connection.run(
                    """
                    INSERT INTO metadata_ignore (scope, scope_id, field, local_value, online_value)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(scope, scope_id, field, local_value, online_value) DO NOTHING
                    """,
                    [
                        .text(ignore.scope.kind),
                        .text(ignore.scope.id),
                        .text(ignore.field.rawValue),
                        .text(ignore.local),
                        .text(ignore.online),
                    ]
                )
            }
        }
    }

    func metadataSnapshot() throws -> MetadataSnapshot {
        var views: [MetadataView] = []
        try connection.run(
            """
            SELECT t.id, t.album_id, t.album_name, t.year, s.online_album, s.online_year, s.ambiguous
            FROM tracks t
            JOIN metadata_state s ON s.track_id = t.id
            WHERE s.checked = 1 AND s.ambiguous = 0
            """
        ) { statement in
            let onlineYear = Self.optionalInt(statement, 5)
            views.append(MetadataView(
                trackID: SQLiteConnection.text(statement, 0),
                albumID: SQLiteConnection.optionalText(statement, 1),
                displayedAlbum: SQLiteConnection.text(statement, 2),
                displayedYear: Int(sqlite3_column_int64(statement, 3)),
                onlineAlbum: SQLiteConnection.optionalText(statement, 4),
                onlineYear: onlineYear == 0 ? nil : onlineYear,
                ambiguous: sqlite3_column_int64(statement, 6) != 0
            ))
        }
        var ignores: [MetadataIgnore] = []
        try connection.run(
            "SELECT scope, scope_id, field, local_value, online_value FROM metadata_ignore"
        ) { statement in
            guard let scope = MetadataIgnoreScope(kind: SQLiteConnection.text(statement, 0), id: SQLiteConnection.text(statement, 1)),
                  let field = MetadataField(rawValue: SQLiteConnection.text(statement, 2))
            else { return }
            ignores.append(MetadataIgnore(
                scope: scope,
                field: field,
                local: SQLiteConnection.text(statement, 3),
                online: SQLiteConnection.text(statement, 4)
            ))
        }
        return MetadataSnapshot(views: views, ignores: ignores)
    }

    func catalogShelf(_ key: String) throws -> (releases: [CatalogRelease], updatedAt: Int64)? {
        var json: String?
        var updated: Int64 = 0
        try connection.run(
            "SELECT mbids_json, updated_at FROM catalog_shelf WHERE shelf_key = ?",
            [.text(key)]
        ) { statement in
            json = SQLiteConnection.text(statement, 0)
            updated = sqlite3_column_int64(statement, 1)
        }
        guard let json, let data = json.data(using: .utf8),
              let mbids = try? JSONSerialization.jsonObject(with: data) as? [String]
        else { return nil }
        var releases: [CatalogRelease] = []
        for mbid in mbids {
            if let release = try catalogRelease(mbid) {
                releases.append(release)
            }
        }
        return (releases, updated)
    }

    private static func jsonInt(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return Int(truncatingIfNeeded: number.int64Value) }
        return nil
    }

    func catalogCount(_ key: String) throws -> Int? {
        var json: String?
        try connection.run(
            "SELECT mbids_json FROM catalog_shelf WHERE shelf_key = ?",
            [.text(key)]
        ) { statement in
            json = SQLiteConnection.text(statement, 0)
        }
        guard let json, let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return Self.jsonInt(object["total"])
    }

    func saveCatalogCount(key: String, total: Int) throws {
        let data = try JSONSerialization.data(withJSONObject: ["total": total])
        let json = String(data: data, encoding: .utf8) ?? "{}"
        try connection.run(
            """
            INSERT INTO catalog_shelf (shelf_key, mbids_json, updated_at) VALUES (?, ?, ?)
            ON CONFLICT(shelf_key) DO UPDATE SET mbids_json = excluded.mbids_json, updated_at = excluded.updated_at
            """,
            [.text(key), .text(json), .int(Self.now)]
        )
    }

    func catalogCursor(_ key: String) throws -> (nextOffset: Int, total: Int, startOffset: Int, wrapped: Bool, updatedAt: Int64)? {
        var json: String?
        var updated: Int64 = 0
        try connection.run(
            "SELECT mbids_json, updated_at FROM catalog_shelf WHERE shelf_key = ?",
            [.text(key)]
        ) { statement in
            json = SQLiteConnection.text(statement, 0)
            updated = sqlite3_column_int64(statement, 1)
        }
        guard let json, let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nextOffset = Self.jsonInt(object["nextOffset"]),
              let total = Self.jsonInt(object["total"]),
              let startOffset = Self.jsonInt(object["startOffset"]),
              let wrapped = Self.jsonInt(object["wrapped"])
        else { return nil }
        return (nextOffset, total, startOffset, wrapped != 0, updated)
    }

    func saveCatalogCursor(key: String, nextOffset: Int, total: Int, startOffset: Int, wrapped: Bool) throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "nextOffset": nextOffset,
            "total": total,
            "startOffset": startOffset,
            "wrapped": wrapped ? 1 : 0,
        ])
        let json = String(data: data, encoding: .utf8) ?? "{}"
        try connection.run(
            """
            INSERT INTO catalog_shelf (shelf_key, mbids_json, updated_at) VALUES (?, ?, ?)
            ON CONFLICT(shelf_key) DO UPDATE SET mbids_json = excluded.mbids_json, updated_at = excluded.updated_at
            """,
            [.text(key), .text(json), .int(Self.now)]
        )
    }

    func saveCatalogShelf(key: String, releases: [CatalogRelease]) throws {
        try connection.transaction {
            for release in releases {
                try upsertRelease(release)
            }
            let mbids = releases.map(\.id)
            let data = try JSONSerialization.data(withJSONObject: mbids)
            let json = String(data: data, encoding: .utf8) ?? "[]"
            try connection.run(
                """
                INSERT INTO catalog_shelf (shelf_key, mbids_json, updated_at) VALUES (?, ?, ?)
                ON CONFLICT(shelf_key) DO UPDATE SET mbids_json = excluded.mbids_json, updated_at = excluded.updated_at
                """,
                [.text(key), .text(json), .int(Self.now)]
            )
        }
    }

    func catalogRelease(_ mbid: String) throws -> CatalogRelease? {
        var found: CatalogRelease?
        try connection.run(
            """
            SELECT mbid, title, artist, year, genre, cover_path, tracks_json
            FROM catalog_release WHERE mbid = ?
            """,
            [.text(mbid)]
        ) { statement in
            found = Self.release(from: statement)
        }
        return found
    }

    func saveCatalogRelease(_ release: CatalogRelease) throws {
        try upsertRelease(release)
    }

    func saveCatalogCover(mbid: String, path: String) throws {
        try connection.run(
            "UPDATE catalog_release SET cover_path = ? WHERE mbid = ?",
            [.text(path), .text(mbid)]
        )
    }

    private func upsertRelease(_ release: CatalogRelease) throws {
        let tracks = try Self.tracksJSON(release.tracks)
        try connection.run(
            """
            INSERT INTO catalog_release (mbid, title, artist, year, genre, cover_path, tracks_json, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(mbid) DO UPDATE SET
              title = excluded.title,
              artist = excluded.artist,
              year = CASE WHEN excluded.year != 0 THEN excluded.year ELSE catalog_release.year END,
              genre = CASE WHEN excluded.genre != '' THEN excluded.genre ELSE catalog_release.genre END,
              cover_path = COALESCE(excluded.cover_path, catalog_release.cover_path),
              tracks_json = COALESCE(excluded.tracks_json, catalog_release.tracks_json),
              updated_at = excluded.updated_at
            """,
            [
                .text(release.id),
                .text(release.title),
                .text(release.artist),
                .int(Int64(release.year)),
                .text(release.genre),
                release.coverPath.map(SQLValue.text) ?? .null,
                tracks.map(SQLValue.text) ?? .null,
                .int(Self.now),
            ]
        )
    }

    private func fileTags(_ trackID: String) throws -> (album: String, year: Int) {
        var album = ""
        var year = 0
        try connection.run(
            "SELECT COALESCE(tag_album_name, album_name), COALESCE(tag_year, year) FROM tracks WHERE id = ?",
            [.text(trackID)]
        ) { statement in
            album = SQLiteConnection.text(statement, 0)
            year = Int(sqlite3_column_int64(statement, 1))
        }
        return (album, year)
    }

    @discardableResult
    private func writeEffective(trackID: String, album: String, year: Int, albumID: String?) throws -> Bool {
        var currentName = ""
        var currentYear = 0
        var currentAlbum: String?
        var found = false
        try connection.run(
            "SELECT album_name, year, album_id FROM tracks WHERE id = ?",
            [.text(trackID)]
        ) { statement in
            found = true
            currentName = SQLiteConnection.text(statement, 0)
            currentYear = Int(sqlite3_column_int64(statement, 1))
            currentAlbum = SQLiteConnection.optionalText(statement, 2)
        }
        guard found else { return false }
        if currentName == album, currentYear == year, currentAlbum == albumID { return false }
        try connection.run(
            "UPDATE tracks SET album_name = ?, year = ?, album_id = ?, updated_at = ? WHERE id = ?",
            [
                .text(album),
                .int(Int64(year)),
                albumID.map(SQLValue.text) ?? .null,
                .int(Self.now),
                .text(trackID),
            ]
        )
        var touched = Set<String>()
        if let currentAlbum, !currentAlbum.isEmpty { touched.insert(currentAlbum) }
        if let albumID, !albumID.isEmpty { touched.insert(albumID) }
        for id in touched {
            try refreshAlbum(id)
        }
        return true
    }

    private func loadState(_ trackID: String) throws -> MetadataState? {
        var state: MetadataState?
        try connection.run(
            """
            SELECT track_id, tag_album, tag_year, filled_album, filled_year, chosen_album, chosen_album_over,
                   chosen_year, chosen_year_over, online_album, online_year, online_mbid, ambiguous, checked,
                   artwork_filled, cover_checked
            FROM metadata_state WHERE track_id = ?
            """,
            [.text(trackID)]
        ) { statement in
            state = MetadataState(
                trackID: SQLiteConnection.text(statement, 0),
                tagAlbum: SQLiteConnection.text(statement, 1),
                tagYear: Int(sqlite3_column_int64(statement, 2)),
                stored: MetadataStored(
                    filledAlbum: SQLiteConnection.optionalText(statement, 3),
                    filledYear: Self.optionalInt(statement, 4),
                    chosenAlbum: SQLiteConnection.optionalText(statement, 5),
                    chosenAlbumOver: SQLiteConnection.optionalText(statement, 6),
                    chosenYear: Self.optionalInt(statement, 7),
                    chosenYearOver: Self.optionalInt(statement, 8)
                ),
                onlineAlbum: SQLiteConnection.optionalText(statement, 9),
                onlineYear: Self.optionalInt(statement, 10),
                onlineMBID: SQLiteConnection.optionalText(statement, 11),
                ambiguous: sqlite3_column_int64(statement, 12) != 0,
                checked: sqlite3_column_int64(statement, 13) != 0,
                artworkFilled: sqlite3_column_int64(statement, 14) != 0,
                coverChecked: sqlite3_column_int64(statement, 15) != 0
            )
        }
        return state
    }

    private func upsertState(_ state: MetadataState) throws {
        try connection.run(
            """
            INSERT INTO metadata_state (
              track_id, tag_album, tag_year, filled_album, filled_year, chosen_album, chosen_album_over,
              chosen_year, chosen_year_over, online_album, online_year, online_mbid, ambiguous, checked,
              artwork_filled, cover_checked, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(track_id) DO UPDATE SET
              tag_album = excluded.tag_album,
              tag_year = excluded.tag_year,
              filled_album = excluded.filled_album,
              filled_year = excluded.filled_year,
              chosen_album = excluded.chosen_album,
              chosen_album_over = excluded.chosen_album_over,
              chosen_year = excluded.chosen_year,
              chosen_year_over = excluded.chosen_year_over,
              online_album = excluded.online_album,
              online_year = excluded.online_year,
              online_mbid = excluded.online_mbid,
              ambiguous = excluded.ambiguous,
              checked = excluded.checked,
              artwork_filled = excluded.artwork_filled,
              cover_checked = excluded.cover_checked,
              updated_at = excluded.updated_at
            """,
            [
                .text(state.trackID),
                .text(state.tagAlbum),
                .int(Int64(state.tagYear)),
                state.stored.filledAlbum.map(SQLValue.text) ?? .null,
                state.stored.filledYear.map { .int(Int64($0)) } ?? .null,
                state.stored.chosenAlbum.map(SQLValue.text) ?? .null,
                state.stored.chosenAlbumOver.map(SQLValue.text) ?? .null,
                state.stored.chosenYear.map { .int(Int64($0)) } ?? .null,
                state.stored.chosenYearOver.map { .int(Int64($0)) } ?? .null,
                state.onlineAlbum.map(SQLValue.text) ?? .null,
                state.onlineYear.map { .int(Int64($0)) } ?? .null,
                state.onlineMBID.map(SQLValue.text) ?? .null,
                .int(state.ambiguous ? 1 : 0),
                .int(state.checked ? 1 : 0),
                .int(state.artworkFilled ? 1 : 0),
                .int(state.coverChecked ? 1 : 0),
                .int(Self.now),
            ]
        )
    }

    private static func optionalInt(_ statement: OpaquePointer, _ index: Int32) -> Int? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        return Int(sqlite3_column_int64(statement, index))
    }

    private static func release(from statement: OpaquePointer) -> CatalogRelease {
        let cover = SQLiteConnection.optionalText(statement, 5)
        let usable = cover.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        return CatalogRelease(
            id: SQLiteConnection.text(statement, 0),
            title: SQLiteConnection.text(statement, 1),
            artist: SQLiteConnection.text(statement, 2),
            year: Int(sqlite3_column_int64(statement, 3)),
            genre: SQLiteConnection.text(statement, 4),
            coverPath: usable,
            tracks: tracks(from: SQLiteConnection.optionalText(statement, 6))
        )
    }

    private static func tracksJSON(_ tracks: [CatalogTrack]) throws -> String? {
        guard !tracks.isEmpty else { return nil }
        let rows: [[String: Any]] = tracks.map {
            ["id": $0.id, "title": $0.title, "lengthMs": $0.lengthMs, "position": $0.position]
        }
        let data = try JSONSerialization.data(withJSONObject: rows)
        return String(data: data, encoding: .utf8)
    }

    private static func tracks(from json: String?) -> [CatalogTrack] {
        guard let json, let data = json.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        return rows.compactMap { row in
            guard let id = row["id"] as? String, let title = row["title"] as? String else { return nil }
            let length = row["lengthMs"] as? Int ?? 0
            let position = row["position"] as? Int ?? 0
            return CatalogTrack(id: id, title: title, lengthMs: length, position: position)
        }
    }
}

private struct MetadataState {
    var trackID: String
    var tagAlbum: String = ""
    var tagYear: Int = 0
    var stored = MetadataStored()
    var onlineAlbum: String?
    var onlineYear: Int?
    var onlineMBID: String?
    var ambiguous = false
    var checked = false
    var artworkFilled = false
    var coverChecked = false
}
