import LyriaCore
import SwiftUI

struct CatalogView: View {
    @EnvironmentObject private var store: AppSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                genreRow
                if library.catalogGenre == CatalogGenres.all {
                    if !library.catalogPopular.isEmpty {
                        feature
                    }
                    ForEach(CatalogGenres.homeNames, id: \.self) { name in
                        if let albums = library.catalogShelves[name], !albums.isEmpty {
                            shelf(name, albums: albums)
                        }
                    }
                } else {
                    genreBody
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 16)
            .lyriaChromeContentPadding()
        }
    }

    private var library: LibraryStore { store.library }

    private var genreRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CatalogGenres.chips, id: \.name) { genre in
                    Button {
                        library.selectCatalogGenre(genre.name)
                    } label: {
                        Text(genre.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(library.catalogGenre == genre.name ? Color.white : LyriaTheme.text2)
                            .padding(.horizontal, 14)
                            .frame(height: 30)
                            .background {
                                if library.catalogGenre == genre.name {
                                    Capsule(style: .continuous)
                                        .fill(LyriaTheme.selectedPillGradient)
                                        .shadow(color: LyriaTheme.primaryDeep.opacity(0.28), radius: 8, y: 4)
                                } else {
                                    Capsule(style: .continuous)
                                        .fill(Color.white.opacity(0.04))
                                }
                            }
                            .overlay {
                                if library.catalogGenre != genre.name {
                                    Capsule(style: .continuous)
                                        .strokeBorder(LyriaTheme.border, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
        }
    }

    private var feature: some View {
        let popular = library.catalogPopular
        let lead = popular[0]
        let ranked = Array(popular.dropFirst().prefix(4))
        return HStack(alignment: .top, spacing: 14) {
            Button {
                store.openCatalogAlbum(lead.id)
            } label: {
                CoverArt(
                    seed: lead.id,
                    artworkPath: lead.coverPath,
                    cornerRadius: 20,
                    decodeEdge: 512
                )
                .frame(maxWidth: .infinity, minHeight: 196)
                .overlay(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [Color(red: 10 / 255, green: 11 / 255, blue: 26 / 255).opacity(0.05), Color(red: 10 / 255, green: 11 / 255, blue: 26 / 255).opacity(0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(kicker(lead))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(red: 217 / 255, green: 208 / 255, blue: 1))
                        Text(lead.title)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(subtitle(lead))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .padding(20)
                }
            }
            .buttonStyle(.plain)

            if !ranked.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("热门排行")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LyriaTheme.foreground)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    ForEach(Array(ranked.enumerated()), id: \.element.id) { index, album in
                        Button {
                            store.openCatalogAlbum(album.id)
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(index + 2)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(LyriaTheme.primary)
                                    .frame(width: 22)
                                CoverArt(
                                    seed: album.id,
                                    artworkPath: album.coverPath,
                                    cornerRadius: 9,
                                    displaySize: CGSize(width: 40, height: 40)
                                )
                                .frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(album.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(LyriaTheme.foreground)
                                        .lineLimit(1)
                                    Text(album.artist)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(LyriaTheme.text2)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if !album.genre.isEmpty {
                                    Text(album.genre)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(LyriaTheme.text3)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 14)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .frame(minWidth: 260, maxWidth: 360)
                .background(LyriaTheme.panel.opacity(0.72))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(LyriaTheme.border, lineWidth: 1)
                )
            }
        }
    }

    @ViewBuilder
    private var genreBody: some View {
        let name = library.catalogGenre
        if let albums = library.catalogShelves[name] {
            if albums.isEmpty {
                Text("这个分类暂时没有专辑")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LyriaTheme.foreground)
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    sectionHead(name, count: albums.count)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 168), spacing: 16)], spacing: 16) {
                        ForEach(albums) { album in
                            CatalogAlbumCard(album: album)
                        }
                    }
                }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 180)
        }
    }

    private func shelf(_ name: String, albums: [CatalogRelease]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHead(name, count: albums.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(albums) { album in
                        CatalogAlbumCard(album: album)
                            .frame(width: 168)
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }

    private func sectionHead(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LyriaTheme.foreground)
            Spacer(minLength: 8)
            Text("\(count) 张专辑")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(LyriaTheme.text3)
        }
    }

    private func kicker(_ album: CatalogRelease) -> String {
        album.genre.isEmpty ? "热门" : "热门 · \(album.genre)"
    }

    private func subtitle(_ album: CatalogRelease) -> String {
        if album.year > 0 { return "\(album.artist) · \(album.year)" }
        return album.artist
    }
}

struct CatalogAlbumCard: View {
    let album: CatalogRelease
    @EnvironmentObject private var store: AppSession

    var body: some View {
        Button { store.openCatalogAlbum(album.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                CoverArt(
                    seed: album.id,
                    artworkPath: album.coverPath,
                    cornerRadius: 0,
                    decodeEdge: CoverArtMetrics.gridCardEdge
                )
                .aspectRatio(1, contentMode: .fit)
                VStack(alignment: .leading, spacing: 3) {
                    Text(album.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LyriaTheme.foreground)
                        .lineLimit(1)
                    Text(album.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(LyriaTheme.text2)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.white.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(LyriaTheme.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct CatalogAlbumDetailView: View {
    let mbid: String
    @EnvironmentObject private var store: AppSession

    var body: some View {
        let album = store.library.catalogRelease(id: mbid)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let album {
                    DetailHero(
                        seed: album.id,
                        artworkPath: album.coverPath,
                        eyebrow: album.genre.isEmpty ? "曲库" : album.genre,
                        title: album.title,
                        subtitle: heroSubtitle(album)
                    ) {
                        EmptyView()
                    }
                    Text("资料来自 MusicBrainz，这里只看资料，不播放在线音频。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(LyriaTheme.text3)
                    if album.tracks.isEmpty {
                        Text("还没有曲目资料")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(LyriaTheme.foreground)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(album.tracks) { track in
                                HStack(spacing: 8) {
                                    Text("\(track.position)")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(LyriaTheme.text3)
                                        .frame(width: 28, alignment: .leading)
                                    Text(track.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(LyriaTheme.foreground)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(TimeFormat.label(ms: track.lengthMs))
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(LyriaTheme.text3)
                                        .frame(width: 52, alignment: .trailing)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 10)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                                }
                            }
                        }
                    }
                    related(to: album)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 220)
                }
            }
            .lyriaChromeContentPadding()
        }
        .onAppear { store.library.ensureCatalogDetail(mbid) }
    }

    private func heroSubtitle(_ album: CatalogRelease) -> String {
        let year = album.year > 0 ? "\(album.year) · " : ""
        let count = album.tracks.isEmpty ? "" : "\(year)\(album.tracks.count) 首"
        if album.tracks.isEmpty {
            return album.year > 0 ? "\(album.artist) · \(album.year)" : album.artist
        }
        return "\(album.artist) · \(count)"
    }

    @ViewBuilder
    private func related(to album: CatalogRelease) -> some View {
        let genre = album.genre
        let items = store.library.catalogKnown.values
            .filter { $0.id != album.id && !$0.genre.isEmpty && $0.genre == genre }
            .sorted { $0.title < $1.title }
            .prefix(6)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("同流派 · \(genre)")
                        .font(.system(size: 16, weight: .semibold))
                    Spacer(minLength: 8)
                    Text("\(items.count) 张")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(LyriaTheme.text3)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(Array(items)) { item in
                            CatalogAlbumCard(album: item)
                                .frame(width: 168)
                        }
                    }
                }
            }
            .padding(.top, 6)
        }
    }
}
