import AppKit
import LyriaCore
import SwiftUI

enum CoverArtMetrics {
    /// Matches album/playlist `GridItem` maximum so decode buckets stay stable as the grid reflows.
    static let gridCardEdge: CGFloat = 220
}

struct CoverArt: View {
    var seed: String
    var artworkPath: String? = nil
    /// When non-empty, wins over `artworkPath` (unless `circle`).
    var artworkPaths: [String] = []
    var systemImage: String = "music.note"
    var cornerRadius: CGFloat = 8
    var circle = false
    var elevated = false
    /// When set, decode at this size and skip measuring the on-screen frame.
    var displaySize: CGSize? = nil
    /// When set, pick the thumbnail bucket from this edge instead of the laid-out size.
    var decodeEdge: CGFloat? = nil
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let shape = circle
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        let paths = displayPaths
        shape
            .fill(LyriaTheme.coverGradient(seed: seed))
            .overlay {
                if let displaySize {
                    sizedCoverContent(
                        paths: paths,
                        width: displaySize.width,
                        height: displaySize.height,
                        decodeEdge: decodeEdge ?? max(displaySize.width, displaySize.height)
                    )
                } else {
                    // Fill the parent-proposed frame. No GeometryReader — decode uses
                    // the caller’s edge (grid cards pass 220) or the grid default.
                    flexibleCoverContent(
                        paths: paths,
                        decodeEdge: decodeEdge ?? CoverArtMetrics.gridCardEdge
                    )
                }
            }
            .clipShape(shape)
            .shadow(color: elevated ? LyriaTheme.primaryDeep.opacity(0.35) : .clear, radius: elevated ? 18 : 0, y: elevated ? 8 : 0)
    }

    /// `circle` forces a single tile. Non-empty `artworkPaths` beats `artworkPath`.
    private var displayPaths: [String] {
        if circle {
            if let first = artworkPaths.first(where: { !$0.isEmpty }) { return [first] }
            if let artworkPath, !artworkPath.isEmpty { return [artworkPath] }
            return []
        }
        let multi = artworkPaths.filter { !$0.isEmpty }
        if !multi.isEmpty {
            return Array(multi.prefix(PlaylistArtwork.maxTiles))
        }
        if let artworkPath, !artworkPath.isEmpty { return [artworkPath] }
        return []
    }

    @ViewBuilder
    private func sizedCoverContent(
        paths: [String],
        width: CGFloat,
        height: CGFloat,
        decodeEdge: CGFloat
    ) -> some View {
        let layoutEdge = max(width, height)
        let decodeScale = layoutEdge > 0 ? Double(decodeEdge / layoutEdge) : 1
        if paths.isEmpty {
            CoverArtImage(
                artworkPath: nil,
                systemImage: systemImage,
                showsIcon: true,
                width: width,
                height: height,
                decodeEdge: decodeEdge,
                displayScale: displayScale
            )
        } else if paths.count == 1 {
            CoverArtImage(
                artworkPath: paths[0],
                systemImage: systemImage,
                showsIcon: true,
                width: width,
                height: height,
                decodeEdge: decodeEdge,
                displayScale: displayScale
            )
        } else {
            let edge = Double(min(width, height))
            let tiles = PlaylistArtwork.tiles(count: paths.count, edge: edge)
            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { index, tile in
                    let tileEdge = max(tile.width, tile.height)
                    CoverArtImage(
                        artworkPath: paths[index],
                        systemImage: systemImage,
                        showsIcon: false,
                        width: CGFloat(tile.width),
                        height: CGFloat(tile.height),
                        decodeEdge: CGFloat(tileEdge * decodeScale),
                        displayScale: displayScale
                    )
                    .frame(width: CGFloat(tile.width), height: CGFloat(tile.height))
                    .clipped()
                    .offset(x: CGFloat(tile.x), y: CGFloat(tile.y))
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func flexibleCoverContent(paths: [String], decodeEdge: CGFloat) -> some View {
        if paths.isEmpty {
            CoverArtImage(
                artworkPath: nil,
                systemImage: systemImage,
                showsIcon: true,
                width: nil,
                height: nil,
                decodeEdge: decodeEdge,
                displayScale: displayScale
            )
        } else if paths.count == 1 {
            CoverArtImage(
                artworkPath: paths[0],
                systemImage: systemImage,
                showsIcon: true,
                width: nil,
                height: nil,
                decodeEdge: decodeEdge,
                displayScale: displayScale
            )
        } else {
            flexibleCollage(paths: paths, decodeEdge: decodeEdge)
        }
    }

    /// Equal left/right and top/bottom splits — no GeometryReader, no absolute offsets.
    /// Tile decode edges come from `PlaylistArtwork.tiles` at the fixed decode edge so
    /// proportions match the old `tileEdge * (decodeEdge / layoutEdge)` math on a square.
    @ViewBuilder
    private func flexibleCollage(paths: [String], decodeEdge: CGFloat) -> some View {
        let decodeTiles = PlaylistArtwork.tiles(count: paths.count, edge: Double(decodeEdge))
        switch paths.count {
        case 2:
            HStack(spacing: 0) {
                collageTile(path: paths[0], decodeTile: decodeTiles[safe: 0], decodeEdge: decodeEdge)
                collageTile(path: paths[1], decodeTile: decodeTiles[safe: 1], decodeEdge: decodeEdge)
            }
        case 3:
            HStack(spacing: 0) {
                collageTile(path: paths[0], decodeTile: decodeTiles[safe: 0], decodeEdge: decodeEdge)
                VStack(spacing: 0) {
                    collageTile(path: paths[1], decodeTile: decodeTiles[safe: 1], decodeEdge: decodeEdge)
                    collageTile(path: paths[2], decodeTile: decodeTiles[safe: 2], decodeEdge: decodeEdge)
                }
            }
        case 4:
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    collageTile(path: paths[0], decodeTile: decodeTiles[safe: 0], decodeEdge: decodeEdge)
                    collageTile(path: paths[1], decodeTile: decodeTiles[safe: 1], decodeEdge: decodeEdge)
                }
                HStack(spacing: 0) {
                    collageTile(path: paths[2], decodeTile: decodeTiles[safe: 2], decodeEdge: decodeEdge)
                    collageTile(path: paths[3], decodeTile: decodeTiles[safe: 3], decodeEdge: decodeEdge)
                }
            }
        default:
            EmptyView()
        }
    }

    private func collageTile(
        path: String,
        decodeTile: ArtworkTileRect?,
        decodeEdge: CGFloat
    ) -> some View {
        let tileDecode: CGFloat = {
            guard let decodeTile else { return decodeEdge / 2 }
            return CGFloat(max(decodeTile.width, decodeTile.height))
        }()
        return CoverArtImage(
            artworkPath: path,
            systemImage: systemImage,
            showsIcon: false,
            width: nil,
            height: nil,
            decodeEdge: tileDecode,
            displayScale: displayScale
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Decoded `NSImage` for a thumb token. Avoids re-parsing JPEG on every body pass.
private enum CoverArtDecodedCache {
    static let images = NSCache<NSString, NSImage>()
}

/// Draws a thumb (or placeholder). Fixed `width`/`height` keep the old sized path;
/// nil fills the parent. Placeholder scales with the card — no GeometryReader.
private struct CoverArtImage: View {
    var artworkPath: String?
    var systemImage: String
    var showsIcon: Bool
    var width: CGFloat?
    var height: CGFloat?
    var decodeEdge: CGFloat
    var displayScale: CGFloat
    @State private var artwork: NSImage?
    @State private var artworkID = ""

    var body: some View {
        let request = ArtworkThumbnails.request(
            sourcePath: artworkPath,
            edgePoints: Double(max(decodeEdge, 0)),
            displayScale: Double(displayScale)
        )
        let taskID = request?.key.token ?? ""
        let shown = image(request: request, taskID: taskID)
        let content = ZStack {
            if let shown {
                Image(nsImage: shown)
                    .resizable()
                    .scaledToFill()
            } else if showsIcon {
                placeholderIcon
            }
        }
        Group {
            if let width, let height {
                content.frame(width: width, height: height)
            } else {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
        }
        .task(id: taskID) {
            await load(request, taskID: taskID)
        }
    }

    @ViewBuilder
    private var placeholderIcon: some View {
        if let width, let height {
            Image(systemName: systemImage)
                .font(.system(size: max(11, width * 0.28), weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: width, height: height)
        } else {
            // ~0.28 of the card edge, same ratio as the sized font path, without measuring.
            Image(systemName: systemImage)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(0.28)
        }
    }

    private func image(request: ArtworkThumbRequest?, taskID: String) -> NSImage? {
        guard let request else { return nil }
        if artworkID == taskID { return artwork }
        if let cached = CoverArtDecodedCache.images.object(forKey: taskID as NSString) {
            return cached
        }
        guard let data = SupportPaths.thumbnails.memoryData(for: request.key),
              let decoded = NSImage(data: data)
        else { return nil }
        CoverArtDecodedCache.images.setObject(decoded, forKey: taskID as NSString)
        return decoded
    }

    private func load(_ request: ArtworkThumbRequest?, taskID: String) async {
        guard let request else {
            artwork = nil
            artworkID = ""
            return
        }
        if let cached = CoverArtDecodedCache.images.object(forKey: taskID as NSString) {
            artwork = cached
            artworkID = taskID
            return
        }
        if let data = SupportPaths.thumbnails.memoryData(for: request.key),
           let decoded = NSImage(data: data) {
            CoverArtDecodedCache.images.setObject(decoded, forKey: taskID as NSString)
            artwork = decoded
            artworkID = taskID
            return
        }
        let data = await SupportPaths.thumbnails.thumbnailJPEG(key: request.key)
        guard !Task.isCancelled else { return }
        let decoded = data.flatMap { NSImage(data: $0) }
        if let decoded {
            CoverArtDecodedCache.images.setObject(decoded, forKey: taskID as NSString)
        }
        artwork = decoded
        artworkID = taskID
    }
}
