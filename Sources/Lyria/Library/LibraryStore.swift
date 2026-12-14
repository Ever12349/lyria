import AppKit
import Foundation
import LyriaCore
import UniformTypeIdentifiers

enum LibraryActivityKind: Equatable {
    case scan
    case add
}

/// Library database façade. Scanning never starts by itself.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var artists: [Artist] = []
    @Published private(set) var albums: [Album] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var scanSession = ScanSession.idle
    @Published private(set) var activityKind: LibraryActivityKind = .scan
    @Published private(set) var metadataMarks: [String: [MetadataDifference]] = [:]
    @Published private(set) var catalogGenre = CatalogGenres.all
    /// Chip row, with 「全部」 first. Loaded from preferences before the first homepage fetch.
    @Published private(set) var catalogGenres = CatalogGenreSelection.row(stored: CatalogGenrePreferenceStore.load())
    @Published private(set) var catalogPopular: [CatalogRelease] = []
    @Published private(set) var catalogShelves: [String: [CatalogRelease]] = [:]
    @Published private(set) var catalogKnown: [String: CatalogRelease] = [:]
    /// Shelves still being fetched. Keys are `catalogPopularLoadingID` and genre names.
    @Published private(set) var catalogLoading: Set<String> = []

    var progressTitle: String {
        switch activityKind {
        case .scan:
            return "正在扫描我的音乐 · \(scanSession.percent)%"
        case .add:
            return "正在添加曲目 · \(scanSession.percent)%"
        }
    }

    var onToast: ((String) -> Void)?
    /// Runs after the database is open and before the catalog snapshot, so MCP can listen within the bridge budget.
    var onDatabaseReady: (() async -> Void)?
    var onLibraryFailed: (() -> Void)?
    var onLoudnessMeasured: ((String, Double?) -> Void)?

    let database = LibraryDatabase()
    let musicBrainz = MusicBrainzClient()
    var metadataViews: [MetadataView] = []
    var metadataIgnores: [MetadataIgnore] = []
    var fillRunning = false
    var fillFailed = Set<String>()
    private var loudnessBackfill: LoudnessBackfill?
    private let securityScope = SecurityScope()
    private var rootPath: String?
    private var didOpen = false
    private var scanCancellation = ScanCancellation()
    private var lastReloadAt: TimeInterval?

    func open() async {
        guard !didOpen else { return }
        didOpen = true
        noteCatalogHomeLoading()
        do {
            let url = try SupportPaths.databaseURL()
            try await database.open(path: url.path)
            await onDatabaseReady?()
            try await reload()
            loadCachedCatalog()
            kickMetadataFill()
            Task { await self.refreshCatalog(force: false) }
            if try await database.repairTagEncodings() {
                try await reload()
            }
            if let stored = try await database.scanRoot() {
                let resolved = stored.bookmark.flatMap { BookmarkData.resolve($0) }
                if let resolved {
                    securityScope.replace(with: resolved)
                }
                let path = resolved.map { PathUtil.standardize($0) } ?? stored.path
                if let resolved, path != stored.path {
                    let bookmark = BookmarkData.make(for: resolved) ?? stored.bookmark
                    try? await database.setScanRoot(path: path, bookmark: bookmark)
                }
                rootPath = path
            }
        } catch {
            catalogLoading.removeAll()
            onToast?(AgentCopy.databaseFailed)
            onLibraryFailed?()
        }
    }

    func isMCPEnabled() async -> Bool {
        let value = try? await database.setting("mcp_enabled")
        return value != "0"
    }

    func setMCPEnabled(_ enabled: Bool) async throws {
        try await database.setSetting("mcp_enabled", enabled ? "1" : "0")
    }

    func isHTTPEnabled() async -> Bool {
        let value = try? await database.setting("http_enabled")
        return value == "1"
    }

    func setHTTPEnabled(_ enabled: Bool) async throws {
        try await database.setSetting("http_enabled", enabled ? "1" : "0")
    }

    /// Folder picker, then an incremental scan. Also used by the empty-library button.
    func scanTracks() {
        guard !scanSession.isRunning else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "扫描"
        panel.message = "选择我的音乐文件夹"
        if let rootPath {
            panel.directoryURL = URL(fileURLWithPath: rootPath, isDirectory: true)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        securityScope.replace(with: url)
        let path = PathUtil.standardize(url)
        let bookmark = BookmarkData.make(for: url)
        guard let cancellation = beginActivity(.scan) else { return }
        Task {
            do {
                try await database.setScanRoot(path: path, bookmark: bookmark)
                rootPath = path
                if cancellation.isCancelled {
                    scanSession = ScanSession(phase: .cancelled, percent: 0)
                    onToast?("已取消扫描")
                    return
                }
                launchScan(rootPath: path, force: false, cancellation: cancellation)
            } catch {
                scanSession = ScanSession(phase: .failed, percent: 0)
                onToast?("无法保存我的音乐路径")
            }
        }
    }

    /// Files only. Does not change the scan root and does not call `finishScan`.
    func addAudioFiles() {
        guard !scanSession.isRunning else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.allowsOtherFileTypes = false
        panel.prompt = "添加"
        panel.message = "选择曲目"
        panel.allowedContentTypes = MetadataReader.audioExtensions.compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls.filter { url in
            MetadataReader.audioExtensions.contains(url.pathExtension.lowercased())
        }
        guard !urls.isEmpty else { return }
        guard let cancellation = beginActivity(.add) else { return }
        launchImport(urls: urls, cancellation: cancellation)
    }

    func cancelScan() {
        guard scanSession.isRunning else { return }
        scanCancellation.cancel()
    }

    func deleteTrack(id: String) async -> Bool {
        await deleteTracks(ids: [id])
    }

    func trackPaths(ids: [String]) async -> [StoredTrackPaths] {
        (try? await database.trackPaths(ids: ids)) ?? []
    }

    /// `URLResourceValues.isUbiquitousItem`. A failed lookup is not ubiquitous.
    func isUbiquitousItem(atPath path: String) -> Bool {
        guard !path.isEmpty else { return false }
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem == true
    }

    /// Trash recorded audio paths, then the existing library delete. `deleteTracks` itself does not trash.
    func trashThenDeleteTracks(ids: [String]) async -> [LibraryRemovalTrackOutcome]? {
        let records = await trackPaths(ids: ids)
        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        var resultByPath: [String: LibraryRemovalFileResult] = [:]
        var orderedPaths: [String] = []
        var seen = Set<String>()
        for id in ids {
            for path in Self.recordedPaths(byID[id]) where seen.insert(path).inserted {
                orderedPaths.append(path)
            }
        }
        for path in orderedPaths {
            resultByPath[path] = Self.trashRecordedFile(at: path)
        }
        let outcomes = ids.map { id -> LibraryRemovalTrackOutcome in
            let results = Self.recordedPaths(byID[id]).map { resultByPath[$0] ?? .missing }
            return LibraryRemovalCopy.trackOutcome(fileResults: results)
        }
        let removed = await deleteTracks(ids: ids)
        return removed ? outcomes : nil
    }

    /// One transaction, then one reload. Artwork files are removed only after the commit.
    func deleteTracks(ids: [String]) async -> Bool {
        guard !ids.isEmpty else { return false }
        do {
            try await database.deleteTracks(ids: ids)
            for id in ids {
                SupportPaths.deleteArtwork(trackID: id)
            }
            try await reload()
            kickMetadataFill()
            return true
        } catch {
            return false
        }
    }

    /// Wipes fingerprints and the track index, then deletes cover originals (and thumbs).
    /// Playlists remain; their track ids become missing. Does not toast.
    func clearLibraryIndex() async -> Bool {
        do {
            try await database.clearLibraryIndex()
            SupportPaths.deleteAllArtwork()
            try await reload()
            return true
        } catch {
            return false
        }
    }

    func stampPlaylistUsed(id: String) async {
        do {
            guard let stamp = try await database.stampPlaylistUsed(id: id) else { return }
            guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
            var next = playlists
            next[index].lastUsedAt = stamp
            playlists = next
        } catch {}
    }

    func createPlaylist(id: String, name: String) async -> Bool {
        do {
            try await database.createPlaylist(id: id, name: name)
            try await reload()
            return true
        } catch {
            return false
        }
    }

    func renamePlaylist(id: String, name: String) async -> Bool {
        do {
            try await database.renamePlaylist(id: id, name: name)
            try await reload()
            return true
        } catch {
            return false
        }
    }

    func deletePlaylist(id: String) async -> Bool {
        do {
            try await database.deletePlaylist(id: id)
            try await reload()
            return true
        } catch {
            return false
        }
    }

    func addTrack(_ trackID: String, to playlistID: String) async -> Bool {
        do {
            let added = try await database.addTrack(trackID, to: playlistID)
            if added { try await reload() }
            return added
        } catch {
            return false
        }
    }

    func removeTrackFromPlaylist(_ trackID: String, playlistID: String) async -> Bool {
        do {
            try await database.removeTrack(trackID, from: playlistID)
            try await reload()
            return true
        } catch {
            return false
        }
    }

    /// Reloads only when at least one track was newly inserted.
    func addTracks(_ trackIDs: [String], to playlistID: String) async -> PlaylistBatchAdd? {
        do {
            let result = try await database.addTracks(trackIDs, to: playlistID)
            if result.added > 0 {
                try await reload()
            }
            return result
        } catch {
            return nil
        }
    }

    /// Reloads only when a link was removed. `nil` is a database error.
    func removeTracksFromPlaylist(_ trackIDs: [String], playlistID: String) async -> Int? {
        do {
            let removed = try await database.removeTracksFromPlaylist(trackIDs, playlistID: playlistID)
            if removed > 0 {
                try await reload()
            }
            return removed
        } catch {
            return nil
        }
    }

    private func beginActivity(_ kind: LibraryActivityKind) -> ScanCancellation? {
        guard !scanSession.isRunning else { return nil }
        let cancellation = ScanCancellation()
        scanCancellation = cancellation
        activityKind = kind
        scanSession = ScanSession(phase: .running, percent: 0)
        lastReloadAt = nil
        return cancellation
    }

    private func launchScan(rootPath: String, force: Bool, cancellation: ScanCancellation) {
        let database = self.database
        Task.detached(priority: .utility) { [weak self] in
            do {
                let outcome = try await LibraryScanner.run(
                    rootPath: rootPath,
                    force: force,
                    database: database,
                    isCancelled: { cancellation.isCancelled }
                ) { percent in
                    guard let store = self else { return }
                    await store.noteProgress(percent)
                }
                guard let store = self else { return }
                await store.completeScan(outcome)
            } catch {
                guard let store = self else { return }
                await store.failScan()
            }
        }
    }

    private func launchImport(urls: [URL], cancellation: ScanCancellation) {
        let database = self.database
        Task.detached(priority: .utility) { [weak self] in
            do {
                let outcome = try await LibraryScanner.importFiles(
                    urls: urls,
                    database: database,
                    isCancelled: { cancellation.isCancelled }
                ) { percent in
                    guard let store = self else { return }
                    await store.noteProgress(percent)
                }
                guard let store = self else { return }
                await store.completeImport(outcome)
            } catch {
                guard let store = self else { return }
                await store.failImport()
            }
        }
    }

    private func noteProgress(_ percent: Int) async {
        guard scanSession.isRunning else { return }
        scanSession = ScanSession(phase: .running, percent: percent)
        let now = Date().timeIntervalSinceReferenceDate
        guard ScanSession.shouldReload(now: now, lastReload: lastReloadAt) else { return }
        lastReloadAt = now
        try? await reload()
    }

    private func completeScan(_ outcome: ScanOutcome) async {
        do {
            _ = try await database.repairTagEncodings()
            try await reload()
        } catch {
            scanSession = ScanSession(phase: .failed, percent: scanSession.percent)
            onToast?("扫描失败")
            return
        }
        if outcome.cancelled {
            scanSession = ScanSession(phase: .cancelled, percent: scanSession.percent)
            kickMetadataFill()
            onToast?("已取消扫描")
            return
        }
        scanSession = ScanSession(phase: .completed, percent: 100)
        kickMetadataFill()
        let count = tracks.filter { !$0.missing }.count
        if outcome.skipped > 0 {
            onToast?("扫描完成 · \(count) 首，跳过 \(outcome.skipped) 个")
        } else {
            onToast?("扫描完成 · \(count) 首")
        }
    }

    private func failScan() async {
        _ = try? await database.repairTagEncodings()
        try? await reload()
        scanSession = ScanSession(phase: .failed, percent: scanSession.percent)
        onToast?("扫描失败")
    }

    private func completeImport(_ outcome: ImportOutcome) async {
        do {
            _ = try await database.repairTagEncodings()
            try await reload()
        } catch {
            scanSession = ScanSession(phase: .failed, percent: scanSession.percent)
            onToast?("添加失败")
            return
        }
        if outcome.cancelled {
            scanSession = ScanSession(phase: .cancelled, percent: scanSession.percent)
            kickMetadataFill()
            onToast?("已取消添加")
            return
        }
        scanSession = ScanSession(phase: .completed, percent: 100)
        kickMetadataFill()
        onToast?(LibraryAdditionCopy.toast(
            added: outcome.added,
            already: outcome.already,
            skipped: outcome.skipped
        ))
    }

    private func failImport() async {
        _ = try? await database.repairTagEncodings()
        try? await reload()
        scanSession = ScanSession(phase: .failed, percent: scanSession.percent)
        onToast?("添加失败")
    }

    func preferLoudness(_ trackID: String?) {
        loudnessBackfill?.prefer(trackID)
    }

    private func startLoudnessBackfill() {
        if loudnessBackfill == nil {
            loudnessBackfill = LoudnessBackfill(database: database) { [weak self] id, lufs in
                self?.applyLoudness(trackID: id, lufs: lufs)
            }
        }
        loudnessBackfill?.kick()
    }

    private func applyLoudness(trackID: String, lufs: Double?) {
        if let index = tracks.firstIndex(where: { $0.id == trackID }) {
            tracks[index] = tracks[index].withIntegratedLUFS(lufs)
        }
        onLoudnessMeasured?(trackID, lufs)
    }

    func reload() async throws {
        let snapshot = try await database.snapshot()
        tracks = snapshot.tracks
        artists = snapshot.artists
        albums = snapshot.albums
        playlists = snapshot.playlists
        let metadata = try await database.metadataSnapshot()
        metadataViews = metadata.views
        metadataIgnores = metadata.ignores
        metadataMarks = MetadataFill.marks(views: metadata.views, ignores: metadata.ignores)
        startLoudnessBackfill()
    }

}

extension LibraryStore {
    /// Primary path, then aliases. Empty strings and duplicates are dropped.
    fileprivate static func recordedPaths(_ record: StoredTrackPaths?) -> [String] {
        guard let record else { return [] }
        var seen = Set<String>()
        return ([record.path] + record.aliases).filter { path in
            !path.isEmpty && seen.insert(path).inserted
        }
    }

    fileprivate static func trashRecordedFile(at path: String) -> LibraryRemovalFileResult {
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        do {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
            return .trashed
        } catch {
            return .failed
        }
    }
}

extension LibraryStore {
    private static let shelfTTL: Int64 = 86_400
    static let catalogPopularLoadingID = "popular"
    private static let popularKey = catalogPopularLoadingID

    func loadCachedCatalog() {
        Task { await self.readCachedCatalog() }
    }

    /// Homepage shelves still visible on the chip row, in the prepared homepage order.
    var homeGenreNames: [String] {
        CatalogGenreSelection.homeNames(among: catalogGenres.map(\.name))
    }

    /// Saves the chip order. Does not change the genre page already on screen.
    func applyCatalogGenres(_ names: [String]) {
        let visible = CatalogGenreSelection.visibleNames(stored: names)
        CatalogGenrePreferenceStore.save(visible)
        catalogGenres = CatalogGenreSelection.row(stored: visible)
    }

    func selectCatalogGenre(_ name: String) {
        catalogGenre = name
        guard name != CatalogGenres.all else { return }
        if (catalogShelves[name] ?? []).isEmpty {
            catalogLoading.insert(name)
        }
        Task { await self.refreshGenre(name, force: false) }
    }

    func isCatalogLoading(_ name: String) -> Bool {
        catalogLoading.contains(name)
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
        for name in homeGenreNames {
            await refreshGenre(name, force: force)
        }
    }

    private func readCachedCatalog() async {
        if let cached = try? await database.catalogShelf(Self.popularKey) {
            catalogPopular = cached.releases
            remember(cached.releases)
        }
        for genre in catalogGenres.map(\.name) where genre != CatalogGenres.all {
            if let cached = try? await database.catalogShelf(shelfKey(genre)) {
                catalogShelves[genre] = cached.releases
                remember(cached.releases)
            }
        }
    }

    private func noteCatalogHomeLoading() {
        catalogLoading.formUnion([Self.popularKey])
        catalogLoading.formUnion(homeGenreNames)
    }

    private func refreshPopular(force: Bool) async {
        if !force, let cached = try? await database.catalogShelf(Self.popularKey),
           Self.isFresh(count: cached.releases.count, updatedAt: cached.updatedAt) {
            catalogLoading.remove(Self.popularKey)
            return
        }
        catalogLoading.insert(Self.popularKey)
        defer { catalogLoading.remove(Self.popularKey) }
        do {
            let releases = try await musicBrainz.popularReleases()
            guard !releases.isEmpty else { return }
            try await database.saveCatalogShelf(key: Self.popularKey, releases: releases)
            catalogPopular = releases
            remember(releases)
            catalogLoading.remove(Self.popularKey)
            await enrich(releases)
            await fetchCovers(releases)
        } catch {}
    }

    private func refreshGenre(_ name: String, force: Bool) async {
        guard CatalogGenres.releaseQuery(for: name) != nil else {
            catalogLoading.remove(name)
            return
        }
        if !force, let cached = try? await database.catalogShelf(shelfKey(name)),
           Self.isFresh(count: cached.releases.count, updatedAt: cached.updatedAt) {
            if catalogShelves[name] == nil {
                catalogShelves[name] = cached.releases
                remember(cached.releases)
            }
            catalogLoading.remove(name)
            return
        }
        catalogLoading.insert(name)
        defer { catalogLoading.remove(name) }
        do {
            let releases = try await musicBrainz.releases(forGenre: name).map { release in
                var copy = release
                if copy.genre.isEmpty { copy.genre = name }
                return copy
            }
            guard !releases.isEmpty else { return }
            try await database.saveCatalogShelf(key: shelfKey(name), releases: releases)
            catalogShelves[name] = releases
            remember(releases)
            catalogLoading.remove(name)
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

    private static func isFresh(count: Int, updatedAt: Int64) -> Bool {
        CatalogShelf.isFresh(
            count: count,
            updatedAt: updatedAt,
            now: Int64(Date().timeIntervalSince1970),
            ttl: shelfTTL
        )
    }
}

/// Holds the scan-root security scope for the life of the store.
private final class SecurityScope: @unchecked Sendable {
    private var url: URL?

    func replace(with url: URL) {
        if self.url == url { return }
        self.url?.stopAccessingSecurityScopedResource()
        self.url = nil
        if url.startAccessingSecurityScopedResource() {
            self.url = url
        }
    }

    deinit {
        url?.stopAccessingSecurityScopedResource()
    }
}

private final class ScanCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}
