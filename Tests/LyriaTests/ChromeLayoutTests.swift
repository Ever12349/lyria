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

    func testSearchWidthsAreFixed() {
        XCTAssertEqual(ChromeLayout.searchWidth, 360)
        XCTAssertEqual(ChromeLayout.searchCompactWidth, 36)
    }
}
