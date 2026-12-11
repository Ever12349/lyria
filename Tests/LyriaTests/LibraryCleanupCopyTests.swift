import XCTest
import LyriaCore

final class LibraryCleanupCopyTests: XCTestCase {
    func testRowCopy() {
        XCTAssertEqual(LibraryCleanupCopy.rowTitle, "清理本地数据")
        XCTAssertEqual(LibraryCleanupCopy.rowDetail, "可清除封面缩略图，或清空我的音乐（不删音频文件）")
        XCTAssertEqual(LibraryCleanupCopy.rowButton, "清理…")
    }

    func testConfirmCopy() {
        XCTAssertEqual(LibraryCleanupCopy.confirmTitle, "清理本地数据")
        XCTAssertTrue(LibraryCleanupCopy.confirmMessage.contains("仅清除封面缩略图"))
        XCTAssertTrue(LibraryCleanupCopy.confirmMessage.contains("清空我的音乐"))
        XCTAssertTrue(LibraryCleanupCopy.confirmMessage.contains("不会删除"))
        XCTAssertTrue(LibraryCleanupCopy.confirmMessage.contains("队列"))
        XCTAssertEqual(LibraryCleanupCopy.clearThumbnails, "仅清除封面缩略图")
        XCTAssertEqual(LibraryCleanupCopy.clearLibrary, "清空我的音乐")
        XCTAssertEqual(LibraryCleanupCopy.cancel, "取消")
    }

    func testToasts() {
        XCTAssertEqual(LibraryCleanupCopy.thumbnailsClearedToast, "已清除封面缩略图")
        XCTAssertEqual(LibraryCleanupCopy.libraryClearedToast, "已清空我的音乐")
        XCTAssertEqual(LibraryCleanupCopy.libraryClearFailedToast, "清空我的音乐失败")
    }
}
