import XCTest
import LyriaCore

final class MetadataFillTests: XCTestCase {
    func testFileTagWinsOverSilentFill() {
        let stored = MetadataStored(filledAlbum: "Filled", filledYear: 1999)
        let merged = MetadataFill.merge(fileAlbum: "From File", fileYear: 2001, stored: stored)
        XCTAssertEqual(merged.album, "From File")
        XCTAssertEqual(merged.year, 2001)
    }

    func testEmptyFileKeepsFillAcrossRescan() {
        let stored = MetadataStored(filledAlbum: "Filled", filledYear: 1999)
        let merged = MetadataFill.merge(fileAlbum: "", fileYear: 0, stored: stored)
        XCTAssertEqual(merged.album, "Filled")
        XCTAssertEqual(merged.year, 1999)
        XCTAssertEqual(merged.albumID, EntityID.album(normalizedName: "Filled"))
    }

    func testChoiceStaysUntilTheFileTagChanges() {
        var stored = MetadataStored(chosenAlbum: "Abbey Road", chosenAlbumOver: "Abbey Rd", chosenYear: 1969, chosenYearOver: 1968)
        let kept = MetadataFill.merge(fileAlbum: "Abbey Rd", fileYear: 1968, stored: stored)
        XCTAssertEqual(kept.album, "Abbey Road")
        XCTAssertEqual(kept.year, 1969)

        let cleared = MetadataFill.merge(fileAlbum: "Revolver", fileYear: 1966, stored: stored)
        XCTAssertEqual(cleared.album, "Revolver")
        XCTAssertEqual(cleared.year, 1966)
        XCTAssertNil(cleared.stored.chosenAlbum)
        XCTAssertNil(cleared.stored.chosenYear)

        stored.chosenAlbum = "Abbey Road"
        stored.chosenAlbumOver = "Abbey Rd"
        let fileCleared = MetadataFill.merge(fileAlbum: "", fileYear: 0, stored: stored)
        XCTAssertEqual(fileCleared.album, "Abbey Road")
        XCTAssertEqual(fileCleared.year, 1969)
    }

    func testYearZeroIsEmptyAndCoverIsNotADifference() {
        let blank = MetadataView(
            trackID: "t1",
            albumID: nil,
            displayedAlbum: "",
            displayedYear: 0,
            onlineAlbum: "Online",
            onlineYear: 2001,
            ambiguous: false
        )
        XCTAssertTrue(MetadataFill.differences(blank).isEmpty)

        let named = MetadataView(
            trackID: "t1",
            albumID: "alb",
            displayedAlbum: "Local",
            displayedYear: 1999,
            onlineAlbum: "Online",
            onlineYear: 2001,
            ambiguous: false
        )
        XCTAssertEqual(MetadataFill.differences(named).map(\.field), [.album, .year])
    }

    func testAmbiguousMatchDoesNotFillOrMark() {
        let rivals = [
            ReleaseCandidate(mbid: "a", title: "One", artist: "Ada", year: 2001, score: 100),
            ReleaseCandidate(mbid: "b", title: "Two", artist: "Ada", year: 2002, score: 96),
        ]
        XCTAssertEqual(MetadataFill.decide(artist: "Ada", candidates: rivals), .ambiguous)
        let view = MetadataView(
            trackID: "t1",
            albumID: "alb",
            displayedAlbum: "Local",
            displayedYear: 1999,
            onlineAlbum: "Online",
            onlineYear: 2001,
            ambiguous: true
        )
        XCTAssertTrue(MetadataFill.differences(view).isEmpty)
        let fill = MetadataFill.silentFill(
            fileAlbum: "",
            fileYear: 0,
            match: ReleaseCandidate(mbid: "a", title: "One", artist: "Ada", year: 2001, score: 100)
        )
        XCTAssertEqual(fill.album, "One")
        XCTAssertEqual(fill.year, 2001)
        XCTAssertNil(MetadataFill.silentFill(fileAlbum: "Kept", fileYear: 2004, match: rivals[0]).album)
        XCTAssertNil(MetadataFill.silentFill(fileAlbum: "Kept", fileYear: 2004, match: rivals[0]).year)
    }

    func testClearMatchRequiresOneRelease() {
        let same = [
            ReleaseCandidate(mbid: "a", title: "One", artist: "Ada", year: 0, score: 100),
            ReleaseCandidate(mbid: "b", title: "One", artist: "Ada", year: 1991, score: 90),
        ]
        guard case .matched(let match) = MetadataFill.decide(artist: "Ada", candidates: same) else {
            return XCTFail("expected a match")
        }
        XCTAssertEqual(match.mbid, "a")
        XCTAssertEqual(match.year, 1991)

        let weak = [ReleaseCandidate(mbid: "a", title: "One", artist: "Ada", year: 2001, score: 40)]
        XCTAssertEqual(MetadataFill.decide(artist: "Ada", candidates: weak), .none)
        let wrongArtist = [ReleaseCandidate(mbid: "a", title: "One", artist: "Other", year: 2001, score: 100)]
        XCTAssertEqual(MetadataFill.decide(artist: "Ada", candidates: wrongArtist), .none)
    }

    func testIgnoreRemembersThePairAndTheAlbum() {
        let older = view("t1", album: "alb", localAlbum: "Local", localYear: 1999, onlineAlbum: "Online", onlineYear: 2001)
        let sibling = view("t2", album: "alb", localAlbum: "Local", localYear: 1999, onlineAlbum: "Online", onlineYear: 2001)
        let later = view("t3", album: "alb", localAlbum: "Local", localYear: 1999, onlineAlbum: "Online", onlineYear: 2001)
        let otherAlbum = view("t4", album: "other", localAlbum: "Local", localYear: 1999, onlineAlbum: "Online", onlineYear: 2001)
        let changedOnline = view("t5", album: "alb", localAlbum: "Local", localYear: 1999, onlineAlbum: "Different", onlineYear: 2001)
        let solo = view("solo", album: nil, localAlbum: "Local", localYear: 1990, onlineAlbum: "Online", onlineYear: 1991)
        let views = [older, sibling, later, otherAlbum, changedOnline, solo]
        let ignores = MetadataFill.ignores(forDismissing: "t1", views: views, existing: [])
        XCTAssertEqual(ignores.count, 2)
        XCTAssertEqual(ignores.first?.scope, .album("alb"))

        let marks = MetadataFill.marks(views: views, ignores: ignores)
        XCTAssertNil(marks["t1"])
        XCTAssertNil(marks["t2"])
        XCTAssertNil(marks["t3"])
        XCTAssertNotNil(marks["t4"])
        XCTAssertEqual(marks["t5"]?.map(\.field), [.album])
        XCTAssertNotNil(marks["solo"])

        let soloIgnore = MetadataFill.ignores(forDismissing: "solo", views: views, existing: [])
        XCTAssertEqual(soloIgnore.first?.scope, .track("solo"))
        let afterSolo = MetadataFill.marks(views: views, ignores: soloIgnore)
        XCTAssertNil(afterSolo["solo"])
        XCTAssertNotNil(afterSolo["t1"])
    }

    func testApplyAndIgnoreStayOnOneTrackWithoutAnAlbum() {
        let solo = view("solo", album: nil, localAlbum: "Local", localYear: 1990, onlineAlbum: "Online", onlineYear: 1991)
        let other = view("other", album: nil, localAlbum: "Local", localYear: 1990, onlineAlbum: "Online", onlineYear: 1991)
        let difference = MetadataDifference(field: .album, local: "Local", online: "Online")
        let writes = MetadataFill.writes(applying: difference, on: "solo", views: [solo, other], ignores: [])
        XCTAssertEqual(writes, [MetadataWrite(trackID: "solo", field: .album, online: "Online")])
    }

    func testAlbumApplyCoversTheSameDifferenceOnly() {
        let match = MetadataDifference(field: .album, local: "Local", online: "Online")
        let year = MetadataDifference(field: .year, local: "1999", online: "2001")
        let views = [
            view("t1", album: "alb", localAlbum: "Local", localYear: 1999, onlineAlbum: "Online", onlineYear: 2001),
            view("t2", album: "alb", localAlbum: "Local", localYear: 1998, onlineAlbum: "Online", onlineYear: 2001),
            view("t3", album: "alb", localAlbum: "Other", localYear: 1999, onlineAlbum: "Online", onlineYear: 2001),
        ]
        let albumWrites = MetadataFill.writes(applying: match, on: "t1", views: views, ignores: [])
        XCTAssertEqual(albumWrites.map(\.trackID), ["t1", "t2"])
        let yearWrites = MetadataFill.writes(applying: year, on: "t1", views: views, ignores: [])
        XCTAssertEqual(yearWrites.map(\.trackID), ["t1", "t3"])
    }

    func testSearchEmptyStateNeedsBothGroupsEmpty() {
        XCTAssertTrue(CatalogSearch.showsEmptyState(localHits: 0, remoteHits: 0))
        XCTAssertFalse(CatalogSearch.showsEmptyState(localHits: 0, remoteHits: 2))
        XCTAssertFalse(CatalogSearch.showsEmptyState(localHits: 1, remoteHits: 0))
    }

    func testHomepageGenresAndRequestPace() {
        let names = CatalogGenres.catalog.map(\.name)
        XCTAssertEqual(names.first, "全部")
        let original = ["流行", "华语流行", "粤语流行", "摇滚", "电子", "嘻哈", "爵士", "古典", "民谣", "金属", "R&B", "灵魂", "布鲁斯", "乡村", "朋克"]
        var index = 0
        for name in names where original.contains(name) {
            XCTAssertEqual(name, original[index])
            index += 1
        }
        XCTAssertEqual(index, original.count)
        XCTAssertEqual(CatalogGenres.releaseQuery(for: "嘻哈"), "tag:\"hip hop\" AND status:official")
        XCTAssertEqual(CatalogGenres.releaseQuery(for: "韩语流行"), "tag:\"k-pop\" AND status:official")
        XCTAssertNil(CatalogGenres.releaseQuery(for: "全部"))
        XCTAssertEqual(CatalogGenres.chipName(forTag: "k-pop"), "韩语流行")
        XCTAssertEqual(CatalogGenreSelection.row(stored: nil).map(\.name), names)
        XCTAssertEqual(CatalogGenreSelection.row(stored: []).map(\.name), ["全部"])
        XCTAssertEqual(
            CatalogGenreSelection.row(stored: ["不存在", "爵士", "爵士", "流行", "全部"]).map(\.name),
            ["全部", "爵士", "流行"]
        )
        XCTAssertEqual(
            CatalogGenreSelection.homeNames(among: ["全部", "爵士", "摇滚", "金属"]),
            ["爵士", "摇滚", "金属"]
        )
        let hidden = CatalogGenreSelection.editorRows(visibleNames: ["流行"])
        let shownAgain = CatalogGenreSelection.settingShown(true, name: "爵士", in: hidden)
        XCTAssertEqual(shownAgain.filter(\.shown).map(\.name), ["流行", "爵士"])
        XCTAssertTrue(MusicBrainzRequest.userAgent.contains("Lyria"))
        XCTAssertTrue(MusicBrainzRequest.userAgent.contains("github.com/Ever12349/lyria"))
        XCTAssertGreaterThanOrEqual(MusicBrainzRequest.minimumInterval, 1)

        let start = Date(timeIntervalSince1970: 1_000)
        var pacer = MusicBrainzRequest.Pacer(interval: 1, now: start)
        XCTAssertEqual(pacer.schedule(now: start), 0)
        XCTAssertEqual(pacer.schedule(now: start), 1)
        XCTAssertEqual(pacer.schedule(now: start.addingTimeInterval(2)), 0)
    }

    func testParsesRecordingSearchAndPopularReleases() {
        let search = """
        {"recordings":[{"score":100,"title":"Song","artist-credit":[{"name":"Ada","joinphrase":" & "},{"name":"Bea"}],
        "releases":[{"id":"rel-1","title":"Album","date":"2001-05-01","artist-credit":[{"name":"Ada"}]}]}]}
        """.data(using: .utf8)!
        let candidates = MusicBrainzParse.recordingCandidates(search)
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0].mbid, "rel-1")
        XCTAssertEqual(candidates[0].title, "Album")
        XCTAssertEqual(candidates[0].year, 2001)
        XCTAssertEqual(candidates[0].artist, "Ada")

        let popular = """
        {"payload":{"releases":[{"release_mbid":"rel-9","release_name":"Hot","artist_name":"Ada","listen_count":40}]}}
        """.data(using: .utf8)!
        let releases = MusicBrainzParse.popularReleases(popular)
        XCTAssertEqual(releases.map(\.id), ["rel-9"])
        XCTAssertEqual(releases[0].title, "Hot")

        let challenge = """
        <!DOCTYPE html><title>Verifying your browser</title>
        <script>f.action="/__meb_verify"</script>
        """.data(using: .utf8)!
        XCTAssertTrue(GatewayPage.isBrowserCheck(challenge))
        XCTAssertNil(GatewayPage.challenge(in: challenge))
        let issued = """
        <!DOCTYPE html><title>Verifying your browser</title>
        <script>(async()=>{const c="abc123",t="1797001106",d=5,g="0".repeat(d);
        f.action="/__meb_verify"})</script>
        """.data(using: .utf8)!
        XCTAssertEqual(
            GatewayPage.challenge(in: issued),
            GatewayChallenge(token: "abc123", issuedAt: "1797001106", difficulty: 5)
        )
        XCTAssertTrue(GatewayPage.digestMeetsDifficulty([0x00, 0x00, 0x0F], difficulty: 5))
        XCTAssertFalse(GatewayPage.digestMeetsDifficulty([0x00, 0x00, 0x10], difficulty: 5))
        XCTAssertTrue(MusicBrainzParse.popularReleases(challenge).isEmpty)
        XCTAssertFalse(GatewayPage.isBrowserCheck(popular))
        XCTAssertFalse(CatalogShelf.isFresh(count: 0, updatedAt: 100, now: 100, ttl: 86_400))
        XCTAssertTrue(CatalogShelf.isFresh(count: 5, updatedAt: 100, now: 200, ttl: 86_400))
        XCTAssertFalse(CatalogShelf.isFresh(count: 5, updatedAt: 100, now: 86_600, ttl: 86_400))
    }

    func testGenrePagesAdvanceUntilTheReportedTotal() {
        XCTAssertEqual(CatalogPaging.pageSize, 24)
        XCTAssertEqual(CatalogPaging.nextOffset(after: 0, total: 137_683), 24)
        XCTAssertEqual(CatalogPaging.nextOffset(after: 48, total: 60), 60)
        XCTAssertTrue(CatalogPaging.hasMore(nextOffset: 24, total: 60))
        XCTAssertFalse(CatalogPaging.hasMore(nextOffset: 60, total: 60))
        XCTAssertTrue(CatalogPaging.hasMore(nextOffset: 12, total: nil))
        XCTAssertEqual(CatalogGenres.releaseQuery(for: "摇滚"), "tag:\"rock\" AND status:official")

        let json = """
        {"count":60,"offset":24,"releases":[{"id":"abc","title":"One","date":"1999","artist-credit":[{"name":"Band","joinphrase":""}]}]}
        """.data(using: .utf8)!
        let page = MusicBrainzParse.releasePage(json)
        XCTAssertEqual(page.total, 60)
        XCTAssertEqual(page.offset, 24)
        XCTAssertEqual(page.releases.map(\.id), ["abc"])
        XCTAssertEqual(MusicBrainzParse.releases(json).map(\.id), ["abc"])
    }

    func testDailyCatalogOffsetStaysPutUntilTheNextDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(
            CatalogDay.stamp(from: Date(timeIntervalSince1970: 1_700_000_000), calendar: calendar),
            "2023-11-14"
        )
        let first = CatalogDay.startOffset(name: "摇滚", day: "2026-12-14", total: 137_683)
        XCTAssertEqual(first, CatalogDay.startOffset(name: "摇滚", day: "2026-12-14", total: 137_683))
        XCTAssertNotEqual(first, CatalogDay.startOffset(name: "摇滚", day: "2026-12-15", total: 137_683))
        XCTAssertEqual(CatalogDay.startOffset(name: "摇滚", day: "2026-12-14", total: 1), 0)
        XCTAssertEqual(CatalogDay.span(forTotal: 137_797), CatalogDay.searchSpan)
        XCTAssertEqual(CatalogDay.span(forTotal: 80), 80)
        let reachable = CatalogDay.startOffset(
            name: "摇滚",
            day: "2026-12-14",
            total: CatalogDay.span(forTotal: 137_797)
        )
        XCTAssertLessThan(reachable, CatalogDay.searchSpan)
        let tail = CatalogDay.slice(nextOffset: 490, startOffset: reachable, total: CatalogDay.searchSpan, limit: 24, wrapped: false)
        XCTAssertEqual(tail?.offset, 490)
        XCTAssertEqual(tail?.count, 10)
        XCTAssertLessThanOrEqual((tail?.offset ?? 0) + (tail?.count ?? 0), CatalogDay.searchSpan)

        let opening = CatalogDay.slice(nextOffset: 90, startOffset: 90, total: 100, limit: 24, wrapped: false)
        XCTAssertEqual(opening, CatalogDaySlice(offset: 90, count: 10, nextOffset: 0, wrapped: true))
        let wrapped = CatalogDay.slice(nextOffset: 0, startOffset: 90, total: 100, limit: 14, wrapped: true)
        XCTAssertEqual(wrapped, CatalogDaySlice(offset: 0, count: 14, nextOffset: 14, wrapped: true))
        XCTAssertTrue(CatalogDay.hasMore(nextOffset: 14, startOffset: 90, total: 100, wrapped: true))
        XCTAssertFalse(CatalogDay.hasMore(nextOffset: 0, startOffset: 0, total: 100, wrapped: true))
        XCTAssertNil(CatalogDay.slice(nextOffset: 90, startOffset: 90, total: 100, limit: 24, wrapped: true))

        let picked = CatalogDay.sampleIndexes(count: 20, take: 5, seed: "popular\n2026-12-14")
        XCTAssertEqual(picked, CatalogDay.sampleIndexes(count: 20, take: 5, seed: "popular\n2026-12-14"))
        XCTAssertEqual(Set(picked).count, 5)
        XCTAssertNotEqual(picked, CatalogDay.sampleIndexes(count: 20, take: 5, seed: "popular\n2026-12-15"))
        XCTAssertTrue(picked.allSatisfy { (0..<20).contains($0) })
    }

    private func view(
        _ id: String,
        album: String?,
        localAlbum: String,
        localYear: Int,
        onlineAlbum: String,
        onlineYear: Int
    ) -> MetadataView {
        MetadataView(
            trackID: id,
            albumID: album,
            displayedAlbum: localAlbum,
            displayedYear: localYear,
            onlineAlbum: onlineAlbum,
            onlineYear: onlineYear,
            ambiguous: false
        )
    }
}
