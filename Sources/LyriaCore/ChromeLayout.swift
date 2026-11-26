import Foundation

/// Fixed chrome metrics for the title row and pinned top chrome.
public enum ChromeLayout {
    public static let titleTopInset: Double = 8
    public static let titleContentHeight: Double = 44
    public static let titleBottomInset: Double = 4
    public static let titleRowHeight: Double = titleTopInset + titleContentHeight + titleBottomInset
    public static let scanBarHeight: Double = 36
    public static let plusButtonSide: Double = 36
    public static let titleRowSpacing: Double = 16
    /// Expanded search field width in the title row.
    public static let searchWidth: Double = 260
    /// Collapsed magnifying-glass capsule when the batch bar is showing.
    public static let searchCompactWidth: Double = 36

    public static func chromeTop(showsScanProgress: Bool, showsPinnedColumnHeader: Bool) -> Double {
        var height = titleRowHeight
        if showsScanProgress {
            height += scanBarHeight
        }
        if showsPinnedColumnHeader {
            height += TrackTableLayout.headerHeight
        }
        return height
    }
}
