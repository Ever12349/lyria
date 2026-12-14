import AppKit
import LyriaCore
import SwiftUI

/// Shared chrome top inset so page hosts and `ContentView` stay in sync without
/// resetting a child `NSHostingView.rootView`.
enum LyriaChromeMetrics {
    @MainActor
    static func topInset(for store: AppSession) -> CGFloat {
        let showsScan = store.scanSession.isRunning
        let showsPinned = showsPinnedColumnHeader(for: store)
        return CGFloat(ChromeLayout.chromeTop(
            showsScanProgress: showsScan,
            showsPinnedColumnHeader: showsPinned
        ))
    }

    /// Local track tables only. A search that also has MusicBrainz rows keeps its header with those rows.
    @MainActor
    static func showsPinnedColumnHeader(for store: AppSession) -> Bool {
        if store.isSearching {
            return !store.searchTracks.isEmpty && store.catalogSearchResults.isEmpty
        }
        if case .library = store.route { return !store.visibleTracks.isEmpty }
        return false
    }
}

/// One keep-alive page: section route or search. Visibility and chrome inset are
/// read from `AppSession` inside this graph so the host never replaces `rootView`.
struct KeepAliveMountedPage: View {
    enum Kind: Equatable {
        case section(NavItem, AppRoute)
        case search
    }

    let kind: Kind
    @EnvironmentObject private var store: AppSession

    var body: some View {
        pageContent
            .environment(\.trackTableIsVisible, isVisible)
            .environment(\.lyriaChromeTopInset, LyriaChromeMetrics.topInset(for: store))
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var isVisible: Bool {
        switch kind {
        case .search:
            return store.isSearching
        case .section(let item, let route):
            guard store.currentSection == item, !store.isSearching else { return false }
            return store.routes(in: item).last == route
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        switch kind {
        case .search:
            SearchResultsView()
        case .section(_, let route):
            LyriaRoutePage(route: route)
        }
    }
}

/// Hosts every mounted section route (and search when present) as its own
/// `NSHostingView`. Outside live resize, inactive pages stay in the tree with
/// opacity 0. During zoom / edge-stretch live resize, invisible hosts are
/// removed from the superview and reattached afterward — objects stay alive.
struct KeepAlivePageHost: NSViewRepresentable {
    @EnvironmentObject private var store: AppSession

    func makeNSView(context: Context) -> KeepAlivePageContainer {
        let container = KeepAlivePageContainer(frame: .zero)
        container.sync(store: store)
        return container
    }

    func updateNSView(_ nsView: KeepAlivePageContainer, context: Context) {
        nsView.sync(store: store)
    }
}

@MainActor
final class KeepAlivePageContainer: NSView {
    private struct Entry {
        var key: String
        var kind: KeepAliveMountedPage.Kind
        var host: NSHostingView<AnyView>
    }

    private var entries: [Entry] = []
    private var entryIndex: [String: Int] = [:]
    /// Hosts removed for live resize; still retained in `entries`.
    private var detachedKeys: Set<String> = []
    private weak var store: AppSession?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        layoutAttachedHosts()
    }

    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        detachInvisibleHosts()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        reattachDetachedHosts()
    }

    /// Forward hits only to the visible page host so opacity-0 siblings above
    /// in z-order cannot steal clicks (multiple `NSHostingView`s, unlike one ZStack).
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.01 else { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        guard let store else { return super.hitTest(point) }
        for entry in entries.reversed() {
            guard entry.host.superview === self else { continue }
            guard Self.isVisible(entry.kind, store: store) else { continue }
            if let hit = entry.host.hitTest(local) {
                return hit
            }
        }
        return nil
    }

    func sync(store: AppSession) {
        self.store = store
        let desired = Self.desiredPages(store: store)
        let desiredKeys = Set(desired.map(\.key))

        // Drop hosts whose route left the stack (or search closed).
        var removed = false
        entries.removeAll { entry in
            guard !desiredKeys.contains(entry.key) else { return false }
            entry.host.removeFromSuperview()
            detachedKeys.remove(entry.key)
            removed = true
            return true
        }
        if removed {
            rebuildIndex()
        }

        // Add new hosts; never reset rootView on existing ones.
        for page in desired {
            if let index = entryIndex[page.key] {
                // Identity reused — kind is fixed for a given key.
                _ = index
                continue
            }
            let root = KeepAliveMountedPage(kind: page.kind)
                .environmentObject(store)
                .environment(store.transport)
                .preferredColorScheme(.dark)
            let host = NSHostingView(rootView: AnyView(root))
            host.sizingOptions = []
            host.translatesAutoresizingMaskIntoConstraints = true
            host.autoresizingMask = [.width, .height]
            host.frame = bounds
            entries.append(Entry(key: page.key, kind: page.kind, host: host))
            entryIndex[page.key] = entries.count - 1
            if !detachedKeys.contains(page.key) {
                addSubview(host)
            }
        }

        // Keep subview order matching desired order (search last / on top).
        reorderAttachedHosts(desiredOrder: desired.map(\.key))

        if inLiveResize {
            detachInvisibleHosts()
        } else if !detachedKeys.isEmpty {
            reattachDetachedHosts()
        }

        layoutAttachedHosts()
    }

    private func rebuildIndex() {
        entryIndex.removeAll(keepingCapacity: true)
        for (index, entry) in entries.enumerated() {
            entryIndex[entry.key] = index
        }
    }

    private func layoutAttachedHosts() {
        let frame = bounds
        for entry in entries where entry.host.superview === self {
            if entry.host.frame != frame {
                entry.host.frame = frame
            }
        }
    }

    private func reorderAttachedHosts(desiredOrder: [String]) {
        var seen = Set<String>()
        let uniqueOrder = desiredOrder.filter { seen.insert($0).inserted }
        let attached = uniqueOrder.compactMap { key -> NSHostingView<AnyView>? in
            guard let entry = entries.first(where: { $0.key == key }),
                  entry.host.superview === self
            else { return nil }
            return entry.host
        }
        guard attached.map({ ObjectIdentifier($0) }) != subviews.map({ ObjectIdentifier($0) }) else { return }
        for host in attached {
            host.removeFromSuperview()
        }
        for host in attached {
            addSubview(host)
            host.frame = bounds
        }
    }

    private func detachInvisibleHosts() {
        guard let store else { return }
        for entry in entries {
            let visible = Self.isVisible(entry.kind, store: store)
            if visible {
                if entry.host.superview !== self {
                    detachedKeys.remove(entry.key)
                    addSubview(entry.host)
                    entry.host.frame = bounds
                }
                continue
            }
            if entry.host.superview === self {
                entry.host.removeFromSuperview()
                detachedKeys.insert(entry.key)
            } else {
                detachedKeys.insert(entry.key)
            }
        }
    }

    private func reattachDetachedHosts() {
        guard !detachedKeys.isEmpty else { return }
        let order = store.map { Self.desiredPages(store: $0).map(\.key) } ?? []
        let keys = order.isEmpty ? Array(detachedKeys) : order
        for key in keys where detachedKeys.contains(key) {
            guard let entry = entries.first(where: { $0.key == key }) else {
                detachedKeys.remove(key)
                continue
            }
            if entry.host.superview !== self {
                addSubview(entry.host)
                entry.host.frame = bounds
            }
            detachedKeys.remove(key)
        }
        // Any leftover detached keys not in desired order
        for key in Array(detachedKeys) {
            guard let entry = entries.first(where: { $0.key == key }) else {
                detachedKeys.remove(key)
                continue
            }
            if entry.host.superview !== self {
                addSubview(entry.host)
                entry.host.frame = bounds
            }
            detachedKeys.remove(key)
        }
        if let store {
            reorderAttachedHosts(desiredOrder: Self.desiredPages(store: store).map(\.key))
        }
    }

    private static func isVisible(_ kind: KeepAliveMountedPage.Kind, store: AppSession) -> Bool {
        switch kind {
        case .search:
            return store.isSearching
        case .section(let item, let route):
            guard store.currentSection == item, !store.isSearching else { return false }
            return store.routes(in: item).last == route
        }
    }

    private static func desiredPages(store: AppSession) -> [(key: String, kind: KeepAliveMountedPage.Kind)] {
        var pages: [(key: String, kind: KeepAliveMountedPage.Kind)] = []
        for item in NavItem.allCases {
            for route in store.routes(in: item) {
                pages.append((
                    store.pageIdentity(item, route),
                    .section(item, route)
                ))
            }
        }
        if store.isSearching {
            pages.append(("search", .search))
        }
        return pages
    }
}
