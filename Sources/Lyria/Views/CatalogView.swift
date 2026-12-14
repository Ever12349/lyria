import LyriaCore
import SwiftUI

struct CatalogView: View {
    @EnvironmentObject private var store: AppSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editingGenres = false
    @State private var genreRowWidth: CGFloat = 0
    @State private var genreContentWidth: CGFloat = 0
    @State private var catalogViewportHeight: CGFloat = 0
    @State private var shelfViewportWidths: [String: CGFloat] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            genreRow
                .padding(.top, 2)
                .lyriaChromeContentPadding()
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !pageIsLoading || reduceMotion)) { context in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if library.catalogGenre == CatalogGenres.all {
                            home(phase: pageIsLoading && !reduceMotion ? shimmerPhase(context.date) : 0.22)
                        } else {
                            genreBody(phase: pageIsLoading && !reduceMotion ? shimmerPhase(context.date) : 0.22)
                        }
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                }
                .coordinateSpace(name: "catalogPage")
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: CatalogViewportHeightKey.self, value: proxy.size.height)
                    }
                }
                .onPreferenceChange(CatalogViewportHeightKey.self) { catalogViewportHeight = $0 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $editingGenres) {
            CatalogGenreEditor(
                visibleNames: library.catalogGenres.map(\.name),
                onCancel: { editingGenres = false },
                onCommit: { names in
                    library.applyCatalogGenres(names)
                    editingGenres = false
                }
            )
        }
    }

    private var pageIsLoading: Bool {
        if library.catalogGenre == CatalogGenres.all {
            return homeIsLoading
        }
        let name = library.catalogGenre
        if library.isCatalogLoadingMore(name) { return true }
        return (library.catalogShelves[name] ?? []).isEmpty && library.isCatalogLoading(name)
    }

    private var homeIsLoading: Bool {
        if !library.catalogPopular.isEmpty { return false }
        if library.homeGenreNames.contains(where: { !(library.catalogShelves[$0] ?? []).isEmpty }) { return false }
        return library.isCatalogLoading(LibraryStore.catalogPopularLoadingID)
            || library.homeGenreNames.contains(where: { library.isCatalogLoading($0) })
    }

    @ViewBuilder
    private func home(phase: CGFloat) -> some View {
        if homeIsLoading {
            CatalogLoadingStatus(title: "正在加载曲库", phase: reduceMotion ? 0.22 : phase)
        }
        if !library.catalogPopular.isEmpty {
            feature
        } else if library.isCatalogLoading(LibraryStore.catalogPopularLoadingID) {
            featureSkeleton(phase: phase)
        }
        ForEach(library.homeGenreNames, id: \.self) { name in
            if let albums = library.catalogShelves[name], !albums.isEmpty {
                shelf(name, albums: albums, phase: phase)
            } else if library.isCatalogLoading(name) {
                shelfSkeleton(phase: phase, title: name)
            }
        }
    }

    private var library: LibraryStore { store.library }

    /// The edit control sits after the last chip until that row no longer fits, then it stays at the trailing edge.
    private var genreEditIsPinned: Bool {
        genreRowWidth > 0 && genreContentWidth > genreRowWidth + 1
    }

    private var genreRow: some View {
        HStack(spacing: 8) {
            if genreEditIsPinned {
                ScrollView(.horizontal, showsIndicators: false) {
                    genreChips
                        .padding(.bottom, 4)
                }
                genreEditButton
                    .padding(.bottom, 4)
            } else {
                genreChips
                    .padding(.bottom, 4)
                genreEditButton
                    .padding(.bottom, 4)
                Spacer(minLength: 0)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: GenreRowWidthKey.self, value: proxy.size.width)
            }
        }
        .background {
            HStack(spacing: 8) {
                genreChips
                genreEditButton
            }
            .fixedSize(horizontal: true, vertical: false)
            .hidden()
            .allowsHitTesting(false)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: GenreContentWidthKey.self, value: proxy.size.width)
                }
            }
        }
        .onPreferenceChange(GenreRowWidthKey.self) { genreRowWidth = $0 }
        .onPreferenceChange(GenreContentWidthKey.self) { genreContentWidth = $0 }
    }

    private var genreChips: some View {
        HStack(spacing: 8) {
            ForEach(library.catalogGenres, id: \.name) { genre in
                genreChip(genre)
            }
        }
    }

    private var genreEditButton: some View {
        Button {
            editingGenres = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .bold))
                Text("编辑")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(LyriaTheme.primary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background {
                Capsule(style: .continuous)
                    .fill(LyriaTheme.primary.opacity(0.16))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(LyriaTheme.primary.opacity(0.55), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
        .accessibilityLabel("编辑分类")
    }

    private func genreChip(_ genre: CatalogGenre) -> some View {
        let selected = library.catalogGenre == genre.name
        return genreChipButton(title: genre.name, selected: selected) {
            library.selectCatalogGenre(genre.name)
        }
    }

    private func genreChipButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? Color.white : LyriaTheme.text2)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background {
                    if selected {
                        Capsule(style: .continuous)
                            .fill(LyriaTheme.selectedPillGradient)
                            .shadow(color: LyriaTheme.primaryDeep.opacity(0.28), radius: 8, y: 4)
                    } else {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    }
                }
                .overlay {
                    if !selected {
                        Capsule(style: .continuous)
                            .strokeBorder(LyriaTheme.border, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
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
    private func genreBody(phase: CGFloat) -> some View {
        let name = library.catalogGenre
        if let albums = library.catalogShelves[name], !albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHead(name, count: albums.count)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 168), spacing: 16)], spacing: 16) {
                    ForEach(albums) { album in
                        CatalogAlbumCard(album: album)
                    }
                }
                catalogLoadMore(name, axis: .vertical, viewport: catalogViewportHeight, space: "catalogPage", phase: phase)
            }
        } else if library.isCatalogLoading(name) {
            VStack(alignment: .leading, spacing: 14) {
                CatalogLoadingStatus(title: "正在加载这个分类", phase: reduceMotion ? 0.22 : phase)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 168), spacing: 16)], spacing: 16) {
                    ForEach(0..<8, id: \.self) { index in
                        CatalogCardSkeleton(phase: phase, seed: index)
                    }
                }
            }
        } else {
            Text("这个分类暂时没有专辑")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LyriaTheme.foreground)
                .frame(maxWidth: .infinity, minHeight: 180)
        }
    }

    private func featureSkeleton(phase: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 14) {
            CatalogShimmer(phase: phase, radius: 20, drawsBorder: true)
                .frame(maxWidth: .infinity, minHeight: 196)
            VStack(alignment: .leading, spacing: 8) {
                CatalogShimmer(phase: phase, radius: 6)
                    .frame(width: 72, height: 14)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                ForEach(0..<4, id: \.self) { index in
                    HStack(spacing: 10) {
                        CatalogShimmer(phase: phase, radius: 4)
                            .frame(width: 14, height: 14)
                        CatalogShimmer(phase: phase, radius: 9)
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 6) {
                            CatalogShimmer(phase: phase, radius: 4)
                                .frame(width: index.isMultiple(of: 2) ? 132 : 108, height: 12)
                            CatalogShimmer(phase: phase, radius: 4)
                                .frame(width: 72, height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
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
        .accessibilityHidden(true)
    }

    private func shelfSkeleton(phase: CGFloat, title: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LyriaTheme.foreground)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(0..<5, id: \.self) { index in
                        CatalogCardSkeleton(phase: phase, seed: index)
                            .frame(width: 168)
                    }
                }
                .padding(.bottom, 4)
            }
        }
        .accessibilityHidden(true)
    }

    private func shimmerPhase(_ date: Date) -> CGFloat {
        let cycle = 1.6
        return CGFloat(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle) / cycle)
    }

    private func shelf(_ name: String, albums: [CatalogRelease], phase: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHead(name, count: albums.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(albums) { album in
                        CatalogAlbumCard(album: album)
                            .frame(width: 168)
                    }
                    catalogLoadMore(name, axis: .horizontal, viewport: shelfViewportWidths[name] ?? 0, space: "shelf-\(name)", phase: phase)
                }
                .padding(.bottom, 4)
            }
            .coordinateSpace(name: "shelf-\(name)")
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: CatalogShelfWidthKey.self, value: proxy.size.width)
                }
            }
            .onPreferenceChange(CatalogShelfWidthKey.self) { shelfViewportWidths[name] = $0 }
        }
    }

    @ViewBuilder
    private func catalogLoadMore(_ name: String, axis: Axis, viewport: CGFloat, space: String, phase: CGFloat) -> some View {
        if library.isCatalogLoadingMore(name) {
            if axis == .vertical {
                VStack(alignment: .leading, spacing: 14) {
                    CatalogLoadingStatus(title: "正在加载更多", phase: phase)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 168), spacing: 16)], spacing: 16) {
                        ForEach(0..<4, id: \.self) { index in
                            CatalogCardSkeleton(phase: phase, seed: index)
                        }
                    }
                }
            } else {
                CatalogCardSkeleton(phase: phase, seed: 0)
                    .frame(width: 168)
            }
        }
        if library.catalogCanLoadMore(name) {
            CatalogEndTrigger(space: space, viewport: viewport, axis: axis) {
                library.loadMoreCatalogGenre(name)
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
                        if store.library.isCatalogDetailLoading(mbid) {
                            CatalogDetailLoading(showsHero: false, title: "正在读取曲目")
                        } else {
                            Text("还没有曲目资料")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(LyriaTheme.foreground)
                                .frame(maxWidth: .infinity, minHeight: 140)
                        }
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
                    CatalogDetailLoading()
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

private struct CatalogLoadingStatus: View {
    var title: String
    var phase: CGFloat

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(LyriaTheme.primary.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0.08, to: 0.4)
                    .stroke(LyriaTheme.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(phase * 360))
            }
            .frame(width: 16, height: 16)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(LyriaTheme.text2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }
}

private struct CatalogShimmer: View {
    var phase: CGFloat
    var radius: CGFloat
    var drawsBorder = false

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.white.opacity(0.05))
            .overlay { sweep }
            .overlay {
                if drawsBorder {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(LyriaTheme.border, lineWidth: 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private var sweep: some View {
        LinearGradient(
            stops: shimmerStops(phase),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .allowsHitTesting(false)
    }
}

private struct CatalogCardSkeleton: View {
    var phase: CGFloat
    var seed: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CatalogShimmer(phase: phase, radius: 0)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 6) {
                CatalogShimmer(phase: phase, radius: 4)
                    .frame(width: seed.isMultiple(of: 2) ? 112 : 92, height: 12)
                CatalogShimmer(phase: phase, radius: 4)
                    .frame(width: 64, height: 10)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(Color.white.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LyriaTheme.border, lineWidth: 1)
        )
        .accessibilityHidden(true)
    }
}

private struct CatalogDetailLoading: View {
    var showsHero = true
    var title = "正在读取专辑"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                detail(phase: 0.22)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    detail(phase: shimmerPhase(context.date))
                }
            }
        }
    }

    private func detail(phase: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            CatalogLoadingStatus(title: title, phase: reduceMotion ? 0.22 : phase)
            if showsHero {
                HStack(alignment: .bottom, spacing: 20) {
                    CatalogShimmer(phase: phase, radius: 16)
                        .frame(width: 160, height: 160)
                    VStack(alignment: .leading, spacing: 10) {
                        CatalogShimmer(phase: phase, radius: 4)
                            .frame(width: 72, height: 12)
                        CatalogShimmer(phase: phase, radius: 6)
                            .frame(width: 220, height: 28)
                        CatalogShimmer(phase: phase, radius: 4)
                            .frame(width: 140, height: 12)
                    }
                    Spacer(minLength: 0)
                }
            }
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { index in
                    HStack(spacing: 8) {
                        CatalogShimmer(phase: phase, radius: 3)
                            .frame(width: 16, height: 10)
                        CatalogShimmer(phase: phase, radius: 4)
                            .frame(width: index.isMultiple(of: 2) ? 180 : 140, height: 12)
                        Spacer(minLength: 8)
                        CatalogShimmer(phase: phase, radius: 3)
                            .frame(width: 36, height: 10)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 12)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    private func shimmerPhase(_ date: Date) -> CGFloat {
        let cycle = 1.6
        return CGFloat(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle) / cycle)
    }
}

/// Highlight travels left to right. Stops stay sorted so the gradient does not fold back.
private func shimmerStops(_ phase: CGFloat) -> [Gradient.Stop] {
    let lead = max(0, phase - 0.18)
    let mid = min(1, phase)
    let hot = min(1, phase + 0.06)
    let tail = min(1, phase + 0.22)
    var stops: [Gradient.Stop] = [
        .init(color: .clear, location: 0),
        .init(color: .clear, location: lead),
        .init(color: Color.white.opacity(0.08), location: mid),
        .init(color: LyriaTheme.primary.opacity(0.32), location: hot),
        .init(color: .clear, location: tail),
        .init(color: .clear, location: 1),
    ]
    for index in stops.indices.dropFirst() where stops[index].location < stops[index - 1].location {
        stops[index] = .init(color: stops[index].color, location: stops[index - 1].location)
    }
    return stops
}

private struct CatalogEndTrigger: View {
    var space: String
    var viewport: CGFloat
    var axis: Axis
    var action: () -> Void

    private struct Probe: Equatable {
        var edge: CGFloat
        var viewport: CGFloat
    }

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .named(space))
            let edge = axis == .vertical ? frame.minY : frame.minX
            Color.clear
                .onChange(of: Probe(edge: edge, viewport: viewport), initial: true) { _, probe in
                    guard probe.viewport > 1, probe.edge < probe.viewport + 64 else { return }
                    action()
                }
        }
        .frame(width: axis == .horizontal ? 1 : nil, height: axis == .vertical ? 1 : nil)
    }
}

private struct CatalogViewportHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct CatalogShelfWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct GenreRowWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct GenreContentWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}
