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
    /// When set with a measured frame, pick the thumbnail bucket from this edge instead of the laid-out size.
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
                    coverContent(
                        paths: paths,
                        width: displaySize.width,
                        height: displaySize.height,
                        decodeEdge: decodeEdge ?? max(displaySize.width, displaySize.height)
                    )
                } else {
                    GeometryReader { geo in
                        coverContent(
                            paths: paths,
                            width: geo.size.width,
                            height: geo.size.height,
                            decodeEdge: decodeEdge ?? max(geo.size.width, geo.size.height)
                        )
                    }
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
    private func coverContent(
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
}

/// Decoded `NSImage` for a thumb token. Avoids re-parsing JPEG on every body pass.
private enum CoverArtDecodedCache {
    static let images = NSCache<NSString, NSImage>()
}

/// Measures itself and asks the thumbnail cache for that bucket. A memory hit is drawn in this body.
private struct CoverArtImage: View {
    var artworkPath: String?
    var systemImage: String
    var showsIcon: Bool
    var width: CGFloat
    var height: CGFloat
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
        ZStack {
            if let shown {
                Image(nsImage: shown)
                    .resizable()
                    .scaledToFill()
            } else if showsIcon {
                Image(systemName: systemImage)
                    .font(.system(size: max(11, width * 0.28), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .frame(width: width, height: height)
        .task(id: taskID) {
            await load(request, taskID: taskID)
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
