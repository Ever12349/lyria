import LyriaCore
import SwiftUI

struct ScanProgressBar: View {
    let title: String
    let percent: Int
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LyriaTheme.foreground)
                    .lineLimit(1)
                ScanProgressFillLayout(percent: percent) {
                    Capsule().fill(LyriaTheme.border)
                    Capsule().fill(LyriaTheme.accentGradient)
                }
                .frame(height: 4)
                .accessibilityLabel(title)
                .accessibilityValue("\(percent)%")
            }
            Button("取消", action: onCancel)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LyriaTheme.text2)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(LyriaTheme.searchFill))
                .overlay(Capsule().strokeBorder(LyriaTheme.border, lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 6)
        .frame(height: CGFloat(ChromeLayout.scanBarHeight))
    }
}

/// Fills the leading portion of the 4pt track to `percent` of the bar's allocated width.
private struct ScanProgressFillLayout: Layout {
    var percent: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 4)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard subviews.count >= 2 else { return }
        subviews[0].place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
        let fraction = CGFloat(min(max(percent, 0), 100)) / 100
        let fillWidth = max(0, bounds.width * fraction)
        subviews[1].place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: fillWidth, height: bounds.height)
        )
    }
}
