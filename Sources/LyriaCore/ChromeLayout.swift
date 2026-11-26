import Foundation

/// Fixed chrome metrics and the title-row search-width formula.
///
/// These numbers used to be measured and written back into view state, which
/// forced a second layout pass. The values are the same; they are now constants
/// or pure functions of the current proposal.
public enum ChromeLayout {
    public static let titleTopInset: Double = 8
    public static let titleContentHeight: Double = 44
    public static let titleBottomInset: Double = 4
    public static let titleRowHeight: Double = titleTopInset + titleContentHeight + titleBottomInset
    public static let scanBarHeight: Double = 36
    public static let plusButtonSide: Double = 36
    public static let titleRowSpacing: Double = 16
    public static let titleFloor: Double = 88
    public static let searchMin: Double = 36
    public static let searchMax: Double = 360
    public static let searchRestingFraction: Double = 0.46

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

    /// Resting search keeps the 46% / 360 cap, minus the plus button and the gap before it.
    /// With the batch capsule, an empty field is 36pt; otherwise it uses leftover space up to 360.
    public static func searchWidth(
        rowWidth: Double,
        showsBatchBar: Bool,
        batchWidth: Double,
        compactSearch: Bool
    ) -> Double {
        let plusReserve = plusButtonSide + titleRowSpacing
        if !showsBatchBar {
            let resting = min(searchMax, rowWidth * searchRestingFraction)
            return min(searchMax, max(searchMin, resting - plusReserve))
        }
        if compactSearch {
            return searchMin
        }
        let gaps = titleRowSpacing * 2
        let leftover = rowWidth - batchWidth - titleFloor - gaps - plusReserve
        return min(searchMax, max(searchMin, leftover))
    }
}
