import LyriaCore
import SwiftUI

struct MetadataDialog: Identifiable, Equatable {
    var trackID: String
    var trackTitle: String
    var items: [MetadataDifference]
    var id: String { trackID }
}

struct MetadataDiffDialog: View {
    @EnvironmentObject private var store: AppSession

    var body: some View {
        if let dialog = store.metadataDialog {
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { store.closeMetadataDialog() }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("专辑资料不一致")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(LyriaTheme.foreground)
                            if !dialog.trackTitle.isEmpty {
                                Text(dialog.trackTitle)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(LyriaTheme.text3)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Button("关闭") { store.closeMetadataDialog() }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(LyriaTheme.text2)
                    }
                    Text("同一张本地专辑里相同的差异会一起换掉。没有专辑时只改这一首。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(LyriaTheme.text3)
                    ForEach(dialog.items) { item in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.field == .album ? "专辑名" : "年份")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(LyriaTheme.text2)
                                Text("本地 \(item.local)")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(LyriaTheme.foreground)
                                    .lineLimit(1)
                                Text("线上 \(item.online)")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(LyriaTheme.primary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Button("改用这一项") { store.applyMetadataDifference(item) }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule(style: .continuous).fill(LyriaTheme.selectedPillGradient))
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    HStack(spacing: 10) {
                        if dialog.items.count > 1 {
                            Button("全部改用") { store.applyAllMetadataDifferences() }
                                .buttonStyle(.plain)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Capsule(style: .continuous).fill(LyriaTheme.selectedPillGradient))
                        }
                        Button("忽略") { store.ignoreMetadataDifferences() }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LyriaTheme.text2)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.06)))
                        Spacer(minLength: 0)
                    }
                }
                .padding(18)
                .frame(maxWidth: 420)
                .background(LyriaTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(LyriaTheme.border, lineWidth: 1)
                )
                .padding(24)
            }
        }
    }
}
