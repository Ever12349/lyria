import LyriaCore
import SwiftUI

struct SearchResultsView: View {
    @EnvironmentObject private var store: AppSession

    var body: some View {
        let local = store.searchTracks
        let remote = store.catalogSearchResults
        if CatalogSearch.showsEmptyState(localHits: local.count, remoteHits: remote.count) {
            if store.catalogSearchPending {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyState(
                    systemImage: "magnifyingglass",
                    title: "无搜索结果",
                    message: "找不到与「\(store.trimmedQuery)」匹配的音乐、艺人或专辑。"
                ) { EmptyView() }
                .lyriaChromeContentPadding()
            }
        } else if remote.isEmpty {
            TrackTable(tracks: local, origin: PlaybackListOrigin.search)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !local.isEmpty {
                        sectionTitle("我的音乐")
                        TrackTableColumnHeader(
                            firstIsSelected: local.first.map { store.selectedTrackIds.contains($0.id) } ?? false
                        )
                        TrackTable(tracks: local, origin: PlaybackListOrigin.search, fillsVertically: false)
                    }
                    sectionTitle("曲库")
                    VStack(spacing: 2) {
                        ForEach(remote) { album in
                            Button {
                                store.openCatalogAlbum(album.id)
                            } label: {
                                HStack(spacing: 10) {
                                    CoverArt(
                                        seed: album.id,
                                        artworkPath: album.coverPath,
                                        cornerRadius: 8,
                                        displaySize: CGSize(width: 36, height: 36)
                                    )
                                    .frame(width: 36, height: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(album.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(LyriaTheme.foreground)
                                            .lineLimit(1)
                                        Text(remoteSubtitle(album))
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(LyriaTheme.text2)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.bottom, 16)
                .lyriaChromeContentPadding()
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(LyriaTheme.text2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func remoteSubtitle(_ album: CatalogRelease) -> String {
        if album.year > 0 { return "\(album.artist) · \(album.year)" }
        return album.artist
    }
}
