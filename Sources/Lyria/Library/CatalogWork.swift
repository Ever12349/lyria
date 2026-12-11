import Foundation
import LyriaCore

extension LibraryStore {
    private static let shelfTTL: Int64 = 86_400
    private static let popularKey = "popular"

    func loadCachedCatalog() {
        Task { await self.readCachedCatalog() }
    }

    func selectCatalogGenre(_ name: String) {
        catalogGenre = name
        guard name != CatalogGenres.all else { return }
        Task { await self.refreshGenre(name, force: false) }
    }

    func catalogRelease(id: String) -> CatalogRelease? {
        catalogKnown[id]
    }

    func ensureCatalogDetail(_ id: String) {
        Task { await self.loadCatalogDetail(id) }
    }

    func searchCatalog(_ query: String) async -> [CatalogRelease] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        do {
            var seen = Set<String>()
            let releases = try await musicBrainz.searchReleases(query: trimmed).filter { seen.insert($0.id).inserted }
            for release in releases {
                try? await database.saveCatalogRelease(release)
                remember(release)
            }
            return releases
        } catch {
            return []
        }
    }

    func applyMetadata(_ difference: MetadataDifference, on trackID: String) async {
        let writes = MetadataFill.writes(
            applying: difference,
            on: trackID,
            views: metadataViews,
            ignores: metadataIgnores
        )
        guard !writes.isEmpty else { return }
        do {
            try await database.applyMetadata(writes)
            try await reload()
        } catch {}
    }

    func ignoreMetadata(on trackID: String) async {
        let ignores = MetadataFill.ignores(
            forDismissing: trackID,
            views: metadataViews,
            existing: metadataIgnores
        )
        guard !ignores.isEmpty else { return }
        do {
            try await database.insertIgnores(ignores)
            try await reload()
        } catch {}
    }

    func kickMetadataFill() {
        guard !fillRunning else { return }
        fillRunning = true
        fillFailed = []
        Task { await self.drainMetadata() }
    }

    func refreshCatalog(force: Bool) async {
        await readCachedCatalog()
        await refreshPopular(force: force)
        for name in CatalogGenres.homeNames {
            await refreshGenre(name, force: force)
        }
    }

    private func readCachedCatalog() async {
        if let cached = try? await database.catalogShelf(Self.popularKey) {
            catalogPopular = cached.releases
            remember(cached.releases)
        }
        for genre in CatalogGenres.chips.map(\.name) where genre != CatalogGenres.all {
            if let cached = try? await database.catalogShelf(shelfKey(genre)) {
                catalogShelves[genre] = cached.releases
                remember(cached.releases)
            }
        }
    }

    private func refreshPopular(force: Bool) async {
        if !force, let cached = try? await database.catalogShelf(Self.popularKey), !Self.isStale(cached.updatedAt) {
            return
        }
        do {
            let releases = try await musicBrainz.popularReleases()
            try await database.saveCatalogShelf(key: Self.popularKey, releases: releases)
            catalogPopular = releases
            remember(releases)
            await enrich(releases)
            await fetchCovers(releases)
        } catch {}
    }

    private func refreshGenre(_ name: String, force: Bool) async {
        guard CatalogGenres.releaseQuery(for: name) != nil else { return }
        if !force, let cached = try? await database.catalogShelf(shelfKey(name)), !Self.isStale(cached.updatedAt) {
            if catalogShelves[name] == nil {
                catalogShelves[name] = cached.releases
                remember(cached.releases)
            }
            return
        }
        do {
            let releases = try await musicBrainz.releases(forGenre: name).map { release in
                var copy = release
                if copy.genre.isEmpty { copy.genre = name }
                return copy
            }
            try await database.saveCatalogShelf(key: shelfKey(name), releases: releases)
            catalogShelves[name] = releases
            remember(releases)
            await fetchCovers(releases)
        } catch {}
    }

    private func loadCatalogDetail(_ id: String) async {
        if let known = catalogKnown[id], !known.tracks.isEmpty { return }
        if let stored = try? await database.catalogRelease(id) {
            remember(stored)
            if !stored.tracks.isEmpty { return }
        }
        do {
            guard var detail = try await musicBrainz.releaseDetail(mbid: id) else { return }
            if detail.genre.isEmpty, let known = catalogKnown[id] {
                detail.genre = known.genre
            }
            detail.coverPath = catalogKnown[id]?.coverPath
            try await database.saveCatalogRelease(detail)
            remember(detail)
            if detail.coverPath == nil {
                await fetchCovers([detail])
            }
        } catch {}
    }

    private func enrich(_ releases: [CatalogRelease]) async {
        for release in releases where release.year == 0 || release.genre.isEmpty {
            if Task.isCancelled { return }
            guard let detail = try? await musicBrainz.releaseDetail(mbid: release.id) else { continue }
            var next = detail
            next.coverPath = catalogKnown[release.id]?.coverPath ?? release.coverPath
            if next.genre.isEmpty { next.genre = release.genre }
            try? await database.saveCatalogRelease(next)
            remember(next)
            if let index = catalogPopular.firstIndex(where: { $0.id == next.id }) {
                catalogPopular[index] = next
            }
        }
    }

    private func fetchCovers(_ releases: [CatalogRelease]) async {
        for release in releases {
            if Task.isCancelled { return }
            if let path = catalogKnown[release.id]?.coverPath, !path.isEmpty { continue }
            guard let data = try? await musicBrainz.coverData(mbid: release.id), !data.isEmpty else { continue }
            guard let path = try? SupportPaths.writeCatalogArtwork(data, mbid: release.id) else { continue }
            try? await database.saveCatalogCover(mbid: release.id, path: path)
            var next = catalogKnown[release.id] ?? release
            next.coverPath = path
            remember(next)
            if let index = catalogPopular.firstIndex(where: { $0.id == next.id }) {
                catalogPopular[index] = next
            }
            var shelves = catalogShelves
            for (name, shelf) in shelves {
                guard let index = shelf.firstIndex(where: { $0.id == next.id }) else { continue }
                var copy = shelf
                copy[index] = next
                shelves[name] = copy
            }
            catalogShelves = shelves
        }
    }

    private func drainMetadata() async {
        defer { fillRunning = false }
        while !Task.isCancelled {
            guard let job = try? await database.nextMetadataJob(excluding: fillFailed) else { return }
            if job.checked {
                await fillCover(trackID: job.trackID, mbid: job.onlineMBID)
                continue
            }
            do {
                let candidates = try await musicBrainz.searchRecordings(
                    title: job.title,
                    artist: job.artist,
                    album: job.tagAlbum
                )
                let decision = MetadataFill.decide(artist: job.artist, candidates: candidates)
                let changed = try await database.recordMetadata(
                    trackID: job.trackID,
                    fileAlbum: job.tagAlbum,
                    fileYear: job.tagYear,
                    decision: decision
                )
                if case .matched(let match) = decision {
                    await fillCover(trackID: job.trackID, mbid: match.mbid)
                } else {
                    try? await database.noteCoverChecked(trackID: job.trackID, filled: false)
                }
                if changed {
                    try? await reload()
                } else if let metadata = try? await database.metadataSnapshot() {
                    metadataViews = metadata.views
                    metadataIgnores = metadata.ignores
                    metadataMarks = MetadataFill.marks(views: metadata.views, ignores: metadata.ignores)
                }
            } catch {
                fillFailed.insert(job.trackID)
            }
        }
    }

    private func fillCover(trackID: String, mbid: String?) async {
        guard let mbid, !mbid.isEmpty else {
            try? await database.noteCoverChecked(trackID: trackID, filled: false)
            return
        }
        if SupportPaths.existingArtwork(trackID: trackID) != nil {
            try? await database.noteCoverChecked(trackID: trackID, filled: false)
            return
        }
        do {
            guard let data = try await musicBrainz.coverData(mbid: mbid), !data.isEmpty else {
                try? await database.noteCoverChecked(trackID: trackID, filled: false)
                return
            }
            _ = try SupportPaths.writeArtwork(data, trackID: trackID)
            try? await database.noteCoverChecked(trackID: trackID, filled: true)
            if let albumID = tracks.first(where: { $0.id == trackID })?.albumId {
                try? await database.refreshAlbum(albumID)
            }
            try? await reload()
        } catch {
            fillFailed.insert(trackID)
        }
    }

    private func remember(_ releases: [CatalogRelease]) {
        for release in releases { remember(release) }
    }

    private func remember(_ release: CatalogRelease) {
        var next = catalogKnown[release.id] ?? release
        next.title = release.title
        next.artist = release.artist
        if release.year != 0 { next.year = release.year }
        if !release.genre.isEmpty { next.genre = release.genre }
        if let cover = release.coverPath, !cover.isEmpty { next.coverPath = cover }
        if !release.tracks.isEmpty { next.tracks = release.tracks }
        catalogKnown[release.id] = next
    }

    private func shelfKey(_ name: String) -> String {
        "genre:\(name)"
    }

    private static func isStale(_ updatedAt: Int64) -> Bool {
        Int64(Date().timeIntervalSince1970) - updatedAt > shelfTTL
    }
}
