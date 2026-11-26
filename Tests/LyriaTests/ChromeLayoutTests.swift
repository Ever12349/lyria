import XCTest
import LyriaCore

final class ChromeLayoutTests: XCTestCase {
    func testTitleRowHeightIsTheSumOfTheFixedInsets() {
        XCTAssertEqual(ChromeLayout.titleTopInset, 8)
        XCTAssertEqual(ChromeLayout.titleContentHeight, 44)
        XCTAssertEqual(ChromeLayout.titleBottomInset, 4)
        XCTAssertEqual(ChromeLayout.titleRowHeight, 8 + 44 + 4)
        XCTAssertEqual(ChromeLayout.titleRowHeight, 56)
    }

    func testChromeTopAddsScanBarAndPinnedHeaderHeights() {
        XCTAssertEqual(
            ChromeLayout.chromeTop(showsScanProgress: false, showsPinnedColumnHeader: false),
            56
        )
        XCTAssertEqual(
            ChromeLayout.chromeTop(showsScanProgress: false, showsPinnedColumnHeader: true),
            88
        )
        XCTAssertEqual(
            ChromeLayout.chromeTop(showsScanProgress: true, showsPinnedColumnHeader: false),
            56 + 36
        )
        XCTAssertEqual(
            ChromeLayout.chromeTop(showsScanProgress: true, showsPinnedColumnHeader: true),
            88 + 36
        )
        XCTAssertEqual(
            ChromeLayout.chromeTop(showsScanProgress: false, showsPinnedColumnHeader: true),
            ChromeLayout.titleRowHeight + TrackTableLayout.headerHeight
        )
    }

    func testSearchWidthRestingOnAWideRowKeepsThe360CapMinusPlusReserve() {
        let width = ChromeLayout.searchWidth(
            rowWidth: 1000,
            showsBatchBar: false,
            batchWidth: 0,
            compactSearch: false
        )
        XCTAssertEqual(width, 308)
        XCTAssertEqual(
            width,
            min(360, max(36, min(360, 1000 * 0.46) - (36 + 16)))
        )
    }

    func testSearchWidthRestingOnANarrowRowUsesTheFractionMinusPlusReserve() {
        let width = ChromeLayout.searchWidth(
            rowWidth: 200,
            showsBatchBar: false,
            batchWidth: 0,
            compactSearch: false
        )
        XCTAssertEqual(
            width,
            min(360, max(36, min(360, 200 * 0.46) - (36 + 16)))
        )
        XCTAssertEqual(width, 40)
    }

    func testSearchWidthRestingNeverDropsBelowTheMinimum() {
        let width = ChromeLayout.searchWidth(
            rowWidth: 80,
            showsBatchBar: false,
            batchWidth: 0,
            compactSearch: false
        )
        XCTAssertEqual(width, 36)
    }

    func testSearchWidthCompactBatchBarIs36() {
        let width = ChromeLayout.searchWidth(
            rowWidth: 800,
            showsBatchBar: true,
            batchWidth: 200,
            compactSearch: true
        )
        XCTAssertEqual(width, 36)
    }

    func testSearchWidthWithBatchBarUsesLeftoverSpaceUpTo360() {
        let capped = ChromeLayout.searchWidth(
            rowWidth: 800,
            showsBatchBar: true,
            batchWidth: 200,
            compactSearch: false
        )
        XCTAssertEqual(capped, 360)

        let leftover = ChromeLayout.searchWidth(
            rowWidth: 500,
            showsBatchBar: true,
            batchWidth: 180,
            compactSearch: false
        )
        XCTAssertEqual(leftover, 500 - 180 - 88 - 32 - 52)
        XCTAssertEqual(leftover, 148)

        let tight = ChromeLayout.searchWidth(
            rowWidth: 400,
            showsBatchBar: true,
            batchWidth: 250,
            compactSearch: false
        )
        XCTAssertEqual(tight, 36)
    }
}
