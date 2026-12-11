import SwiftUI
import AppKit

private let deepSpace = NSColor(
    calibratedRed: 10 / 255,
    green: 11 / 255,
    blue: 26 / 255,
    alpha: 1
)

/// Music.app-style chrome. Native title bar owns drag + double-click zoom.
/// Sidebar passthrough is the system titlebar height — not a fixed 52pt strip.
/// In the detail column, empty space in the title/search row also passes through.
struct WindowChromeConfigurer: NSViewRepresentable {
    var detailMinX: CGFloat
    var titleRowHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = ChromeAnchor()
        view.detailMinX = detailMinX
        view.titleRowHeight = titleRowHeight
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? ChromeAnchor else { return }
        view.detailMinX = detailMinX
        view.titleRowHeight = titleRowHeight
        guard let window = view.window else { return }
        WindowChromeConfigurer.applyChromeFlags(to: window)
        WindowChromeConfigurer.applyLayout(to: window, detailMinX: detailMinX, titleRowHeight: titleRowHeight)
        if WindowChromeConfigurer.needsPlacement(window) {
            WindowChromeConfigurer.applyPlacement(to: window, detailMinX: detailMinX, titleRowHeight: titleRowHeight)
        }
    }
}

/// Applies chrome once the anchor is in a window. `makeNSView` often runs before `window` exists.
private final class ChromeAnchor: NSView {
    var detailMinX: CGFloat = 252
    var titleRowHeight: CGFloat = 56

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        WindowChromeConfigurer.apply(to: window, detailMinX: detailMinX, titleRowHeight: titleRowHeight)
    }
}

extension WindowChromeConfigurer {
    /// Cheap path: only passthrough insets. Safe to run on every SwiftUI tick.
    static func applyLayout(to window: NSWindow, detailMinX: CGFloat, titleRowHeight: CGFloat) {
        if let passthrough = window.contentView as? TitlebarPassthroughContentView {
            passthrough.detailMinX = detailMinX
            passthrough.titleRowHeight = titleRowHeight
        }
    }

    /// Re-asserts window chrome flags without resizing the frame.
    /// SwiftUI can reinstall a toolbar after the first apply; this must run
    /// on every `updateNSView` so a leftover toolbar is cleared.
    static func applyChromeFlags(to window: NSWindow) {
        // Insert only — never replace styleMask. AppKit toggles .fullScreen itself;
        // assigning a fixed mask strips it and breaks traffic lights in fullscreen.
        var mask = window.styleMask
        mask.insert([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
        if window.styleMask != mask { window.styleMask = mask }

        if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
        if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }
        if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }
        if window.toolbar != nil { window.toolbar = nil }
        if window.backgroundColor != deepSpace { window.backgroundColor = deepSpace }
        if !window.isOpaque { window.isOpaque = true }
        if window.isMovableByWindowBackground { window.isMovableByWindowBackground = false }

        if !mask.contains(.fullScreen) {
            for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                if let button = window.standardWindowButton(type) {
                    button.isHidden = false
                    button.alphaValue = 1
                }
            }
        }
    }

    /// Full chrome setup on attach: flags, minimum size, and content wrapper.
    static func apply(to window: NSWindow?, detailMinX: CGFloat, titleRowHeight: CGFloat) {
        guard let window else { return }
        applyChromeFlags(to: window)
        applyPlacement(to: window, detailMinX: detailMinX, titleRowHeight: titleRowHeight)
    }

    /// Minimum-size clamp and content wrapper.
    /// Not called from `layout()` — `enforceMinimumSize` may `setFrame`.
    fileprivate static func applyPlacement(to window: NSWindow, detailMinX: CGFloat, titleRowHeight: CGFloat) {
        enforceMinimumSize(on: window)
        TitlebarPassthroughContentView.installIfNeeded(on: window)
        applyLayout(to: window, detailMinX: detailMinX, titleRowHeight: titleRowHeight)
        syncFullScreenState(on: window)
        if let passthrough = window.contentView as? TitlebarPassthroughContentView {
            passthrough.needsMinimumSizeEnforce = false
        }
    }

    /// Wrapper missing, fullscreen change, or a pending min-size clamp.
    fileprivate static func needsPlacement(_ window: NSWindow) -> Bool {
        guard let content = window.contentView as? TitlebarPassthroughContentView else {
            return true
        }
        let inFullScreen = window.styleMask.contains(.fullScreen)
        return content.lastFullScreen != inFullScreen || content.needsMinimumSizeEnforce
    }

    fileprivate static func syncFullScreenState(on window: NSWindow) {
        let inFullScreen = window.styleMask.contains(.fullScreen)
        guard let passthrough = window.contentView as? TitlebarPassthroughContentView else { return }
        if passthrough.lastFullScreen != inFullScreen {
            passthrough.needsMinimumSizeEnforce = true
        }
        passthrough.lastFullScreen = inFullScreen
    }

    /// SwiftUI `.frame(minWidth:minHeight:)` does not clamp `NSWindow`. Set both mins and grow a frame that is already smaller.
    private static func enforceMinimumSize(on window: NSWindow) {
        let minimum = NSSize(width: LyriaTheme.windowMinimum.width, height: LyriaTheme.windowMinimum.height)
        if window.minSize != minimum { window.minSize = minimum }
        if window.contentMinSize != minimum { window.contentMinSize = minimum }
        let frame = window.frame
        guard frame.width < minimum.width || frame.height < minimum.height else { return }
        let width = max(frame.width, minimum.width)
        let height = max(frame.height, minimum.height)
        let origin = NSPoint(x: frame.origin.x, y: frame.origin.y + frame.height - height)
        window.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
    }
}

/// Returns nil in drag regions so NSThemeFrame can drag and zoom.
/// Search, back, and batch buttons in the title row stay clickable.
///
/// Zoom strategy (hybrid B): the hosted SwiftUI shell reflows at the real
/// window size so chrome is not rubber-banded. `TrackTableView` defers its
/// expensive column `tile()` until live resize ends. Full-tree pin-and-scale
/// remains in this file but stays off — non-uniform layer scale looked smooth
/// yet distorted the page.
final class TitlebarPassthroughContentView: NSView {
    /// When true, zoom pins the hosted view and layer-scales it (old path).
    /// Off: shell layouts live; table settles after resize (hybrid B).
    private static let pinAndScaleDuringZoom = false

    var detailMinX: CGFloat = 252
    var titleRowHeight: CGFloat = 56
    private weak var hosted: NSView?
    private var scaleStage: ZoomScaleStage?
    private var scaleContainer: ZoomScaleContainer?
    /// Last `styleMask` `.fullScreen` seen by `applyPlacement` or `layout`.
    fileprivate var lastFullScreen = false
    /// Set when fullscreen changes in `layout()`, so `updateNSView` can still clamp min size (not from `layout()`).
    fileprivate var needsMinimumSizeEnforce = false

    private var notificationObservers: [NSObjectProtocol] = []
    private let hostedFlexibleMask: NSView.AutoresizingMask = [.width, .height]

    private var pinActive = false
    private var isSettling = false
    private var inFullscreenTransition = false
    private var pinnedHostedFrame: NSRect = .zero
    private var lastSeenBounds: NSRect?
    private var lastBoundsChangeAt: TimeInterval = 0
    /// After settle, ignore second-tick arming so the layout pass cannot immediately re-pin.
    private var ignoreArmUntil: TimeInterval = 0
    private var settleWork: DispatchWorkItem?
    private var savedHostedAutoresizingMask: NSView.AutoresizingMask = [.width, .height]
    private var savedContainerAutoresizingMask: NSView.AutoresizingMask = [.width, .height]
    /// Only used after `viewDidEndLiveResize` / `didEndLiveResizeNotification`, to land the final frame.
    private let postEndLiveResizeDelay: TimeInterval = 0.02
    /// Zoom frames can be spaced well over 40ms while the first live layouts are still expensive.
    private let secondTickWindow: TimeInterval = 0.30
    private let defaultLayerAnchor = CGPoint(x: 0.5, y: 0.5)

    @discardableResult
    static func installIfNeeded(on window: NSWindow) -> Bool {
        guard let current = window.contentView else { return false }

        if let existing = current as? TitlebarPassthroughContentView {
            existing.ensureScaleHierarchy()
            existing.applyHostedFrame()
            return false
        }

        let wrapper = TitlebarPassthroughContentView(frame: current.frame)
        wrapper.wantsLayer = false
        if wrapper.autoresizingMask != wrapper.hostedFlexibleMask {
            wrapper.autoresizingMask = wrapper.hostedFlexibleMask
        }

        current.removeFromSuperview()
        if current.translatesAutoresizingMaskIntoConstraints != true {
            current.translatesAutoresizingMaskIntoConstraints = true
        }
        wrapper.hosted = current
        wrapper.installScaleHierarchy(around: current)
        window.contentView = wrapper
        wrapper.lastSeenBounds = wrapper.bounds
        wrapper.reinstallNotifications()
        return true
    }

    /// wrapper → stage (layer-backed, fills, never scaled) → container (scaled) → hosted.
    private func installScaleHierarchy(around hostedView: NSView) {
        let stage = ZoomScaleStage(frame: bounds)
        if stage.autoresizingMask != hostedFlexibleMask {
            stage.autoresizingMask = hostedFlexibleMask
        }
        let container = ZoomScaleContainer(frame: stage.bounds)
        if container.autoresizingMask != hostedFlexibleMask {
            container.autoresizingMask = hostedFlexibleMask
        }
        if hostedView.autoresizingMask != hostedFlexibleMask {
            hostedView.autoresizingMask = hostedFlexibleMask
        }
        hostedView.frame = container.bounds
        container.addSubview(hostedView)
        stage.addSubview(container)
        addSubview(stage)
        scaleStage = stage
        scaleContainer = container
        hosted = hostedView
    }

    fileprivate func ensureScaleHierarchy() {
        if let stage = scaleStage, let container = scaleContainer, let hosted, hosted.superview === container, container.superview === stage, stage.superview === self {
            return
        }
        guard let hosted else { return }
        hosted.removeFromSuperview()
        scaleContainer?.removeFromSuperview()
        scaleStage?.removeFromSuperview()
        scaleContainer = nil
        scaleStage = nil
        if hosted.translatesAutoresizingMaskIntoConstraints != true {
            hosted.translatesAutoresizingMaskIntoConstraints = true
        }
        installScaleHierarchy(around: hosted)
    }

    deinit {
        settleWork?.cancel()
        clearNotificationObservers()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reinstallNotifications()
    }

    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        guard Self.pinAndScaleDuringZoom else {
            endPinAndScale()
            return
        }
        if isUserDragResize {
            endPinAndScale()
            return
        }
        // Window zoom also starts live-resize, often with the mouse up.
        if !inFullscreenTransition {
            beginPinAndScale()
        }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        handleLiveResizeEnded()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let old = bounds.size
        // Arm before super so autoresizing cannot resize hosted on the first zoom frame.
        if old != newSize, shouldBeginPinAndScale() {
            beginPinAndScale()
        }
        super.setFrameSize(newSize)
        if old != newSize {
            if pinActive {
                holdPinnedHostedFrame()
                applyContainerScaleTransform()
            }
            noteBoundsMayHaveChanged()
        }
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        if pinActive {
            if let stage = scaleStage, stage.frame != bounds {
                stage.frame = bounds
            }
            holdPinnedHostedFrame()
            return
        }
        super.resizeSubviews(withOldSize: oldSize)
    }

    override func layout() {
        super.layout()
        guard let window else {
            applyHostedFrame()
            return
        }

        let inFullScreen = window.styleMask.contains(.fullScreen)
        if inFullScreen != lastFullScreen {
            lastFullScreen = inFullScreen
            needsMinimumSizeEnforce = true
            WindowChromeConfigurer.applyChromeFlags(to: window)
            inFullscreenTransition = false
            endPinAndScale()
            applyHostedFrame()
            return
        }

        if inFullscreenTransition || isUserDragResize {
            endPinAndScale()
            applyHostedFrame()
            return
        }

        noteBoundsMayHaveChanged()
        if pinActive {
            holdPinnedHostedFrame()
            applyContainerScaleTransform()
            return
        }
        applyHostedFrame()
    }

    /// Mouse-down edge drag must stay live. System zoom can also set
    /// `inLiveResize` with the mouse up; that path uses pin-and-scale.
    private var isUserDragResize: Bool {
        window?.inLiveResize == true && NSEvent.pressedMouseButtons != 0
    }

    /// Animated zoom (menu or green button), not a mouse-down edge drag.
    private var isAnimatedZoomResize: Bool {
        window?.inLiveResize == true && NSEvent.pressedMouseButtons == 0
    }

    private func shouldBeginPinAndScale() -> Bool {
        guard Self.pinAndScaleDuringZoom else { return false }
        guard !pinActive, !isSettling, !inFullscreenTransition, !isUserDragResize else {
            return false
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now < ignoreArmUntil { return false }
        if isAnimatedZoomResize { return true }
        return lastBoundsChangeAt > 0 && (now - lastBoundsChangeAt) < secondTickWindow
    }

    private func noteBoundsMayHaveChanged() {
        guard !isSettling, !inFullscreenTransition, !isUserDragResize else { return }
        let changed = lastSeenBounds.map { $0 != bounds } ?? false
        let now = ProcessInfo.processInfo.systemUptime
        if pinActive {
            if changed {
                lastSeenBounds = bounds
                lastBoundsChangeAt = now
            }
            return
        }
        guard changed else { return }
        let arm = shouldBeginPinAndScale()
        lastBoundsChangeAt = now
        lastSeenBounds = bounds
        if arm {
            beginPinAndScale()
        }
    }

    private func beginPinAndScale() {
        guard !pinActive, !isSettling, !inFullscreenTransition, !isUserDragResize else { return }
        ensureScaleHierarchy()
        guard let hosted, let container = scaleContainer, hosted.superview === container else { return }
        settleWork?.cancel()
        settleWork = nil

        var frame = container.frame
        if frame.width <= 1 || frame.height <= 1 {
            frame = hosted.frame
        }
        if frame.width <= 1 || frame.height <= 1 {
            frame = bounds
        }
        guard frame.width > 1, frame.height > 1 else { return }
        frame.origin = .zero

        pinnedHostedFrame = frame
        savedHostedAutoresizingMask = hosted.autoresizingMask
        if hosted.autoresizingMask != [] {
            hosted.autoresizingMask = []
        }
        savedContainerAutoresizingMask = container.autoresizingMask
        if container.autoresizingMask != [] {
            container.autoresizingMask = []
        }
        if let stage = scaleStage, stage.frame != bounds {
            stage.frame = bounds
        }
        if container.frame != pinnedHostedFrame {
            container.frame = pinnedHostedFrame
        }
        if hosted.frame != container.bounds {
            hosted.frame = container.bounds
        }

        pinActive = true
        lastSeenBounds = bounds
        applyContainerScaleTransform()
    }

    private func holdPinnedHostedFrame() {
        guard pinActive else { return }
        if let stage = scaleStage, stage.frame != bounds {
            stage.frame = bounds
        }
        if let container = scaleContainer, container.frame != pinnedHostedFrame {
            container.frame = pinnedHostedFrame
        }
        if let hosted {
            let target = scaleContainer?.bounds ?? pinnedHostedFrame
            if hosted.frame != target {
                hosted.frame = target
            }
            // The frame did not change, so SwiftUI does not need a layout pass
            // on this zoom tick.
            if hosted.needsLayout {
                hosted.needsLayout = false
            }
        }
    }

    /// Scale only the container we own so the pinned page fills the current
    /// wrapper bounds. Never mutates `hosted.layer`.
    private func applyContainerScaleTransform() {
        guard pinActive, let container = scaleContainer else { return }
        let from = pinnedHostedFrame
        guard from.width > 1, from.height > 1, bounds.width > 1, bounds.height > 1 else { return }
        if let stage = scaleStage, stage.frame != bounds {
            stage.frame = bounds
        }
        if container.frame != from {
            container.frame = from
        }
        guard let layer = container.layer else { return }

        // Container and stage are unflipped. Position is in the stage
        // superlayer, whose bounds match the wrapper once the stage is filled.
        // Default center anchor + current mid maps the pinned rect onto
        // bounds even if AppKit resets the anchor to (0.5, 0.5).
        let sx = bounds.width / from.width
        let sy = bounds.height / from.height
        let center = CGPoint(x: bounds.midX, y: bounds.midY)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.anchorPoint = defaultLayerAnchor
        layer.position = center
        if layer.masksToBounds {
            layer.masksToBounds = false
        }
        layer.transform = CATransform3DMakeScale(sx, sy, 1)
        CATransaction.commit()
    }

    /// Tied to the real end of live resize, not a quiet-bounds timer.
    private func handleLiveResizeEnded() {
        if isUserDragResize {
            endPinAndScale()
            applyHostedFrame()
            return
        }
        if pinActive {
            scheduleSettleAfterLiveResizeEnded()
            return
        }
        applyHostedFrame()
    }

    private func scheduleSettleAfterLiveResizeEnded() {
        guard pinActive, !inFullscreenTransition, !isUserDragResize else { return }
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.settleWork = nil
            self?.endPinAndScale()
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + postEndLiveResizeDelay, execute: work)
    }

    private func endPinAndScale() {
        guard pinActive || isSettling else {
            settleWork?.cancel()
            settleWork = nil
            return
        }
        isSettling = true
        settleWork?.cancel()
        settleWork = nil

        if let container = scaleContainer, let layer = container.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.transform = CATransform3DIdentity
            layer.anchorPoint = defaultLayerAnchor
            CATransaction.commit()
        }
        if let hosted, hosted.autoresizingMask != savedHostedAutoresizingMask {
            hosted.autoresizingMask = savedHostedAutoresizingMask
        }
        if let container = scaleContainer, container.autoresizingMask != savedContainerAutoresizingMask {
            container.autoresizingMask = savedContainerAutoresizingMask
        }
        applyIdleFrames()
        resetContainerLayerGeometry()

        pinActive = false
        if let hosted, hosted.superview === scaleContainer, hosted.frame.width > 1, hosted.frame.height > 1 {
            hosted.layoutSubtreeIfNeeded()
        }

        lastSeenBounds = bounds
        lastBoundsChangeAt = 0
        ignoreArmUntil = ProcessInfo.processInfo.systemUptime + 0.40
        isSettling = false
    }

    private func applyIdleFrames() {
        if let stage = scaleStage, stage.frame != bounds {
            stage.frame = bounds
        }
        if let container = scaleContainer, container.frame != bounds {
            container.frame = bounds
        }
        if let hosted {
            let target = scaleContainer?.bounds ?? bounds
            if hosted.frame != target {
                hosted.frame = target
            }
        }
    }

    private func resetContainerLayerGeometry() {
        guard let container = scaleContainer, let layer = container.layer else { return }
        // Position is in the stage. After container.frame = bounds, the
        // AppKit-default geometry is center anchor at the frame mid.
        let mid = CGPoint(x: container.frame.midX, y: container.frame.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DIdentity
        layer.anchorPoint = defaultLayerAnchor
        layer.position = mid
        CATransaction.commit()
    }

    fileprivate func applyHostedFrame() {
        if pinActive {
            holdPinnedHostedFrame()
            applyContainerScaleTransform()
            return
        }
        if isSettling { return }
        applyIdleFrames()
    }

    private func reinstallNotifications() {
        clearNotificationObservers()
        guard let window else { return }
        let center = NotificationCenter.default
        let begin: [Notification.Name] = [
            NSWindow.willEnterFullScreenNotification,
            NSWindow.willExitFullScreenNotification
        ]
        let end: [Notification.Name] = [
            NSWindow.didEnterFullScreenNotification,
            NSWindow.didExitFullScreenNotification
        ]
        for name in begin {
            notificationObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.handleFullscreenWillChange()
            })
        }
        for name in end {
            notificationObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.handleFullscreenDidChange()
            })
        }
        notificationObservers.append(center.addObserver(
            forName: NSWindow.didEndLiveResizeNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.handleLiveResizeEnded()
        })
    }

    private func handleFullscreenWillChange() {
        inFullscreenTransition = true
        endPinAndScale()
        if let window {
            WindowChromeConfigurer.applyChromeFlags(to: window)
        }
        applyHostedFrame()
    }

    private func handleFullscreenDidChange() {
        inFullscreenTransition = false
        if let window {
            WindowChromeConfigurer.applyChromeFlags(to: window)
            let inFullScreen = window.styleMask.contains(.fullScreen)
            if lastFullScreen != inFullScreen {
                lastFullScreen = inFullScreen
                needsMinimumSizeEnforce = true
            }
        }
        lastSeenBounds = bounds
        applyHostedFrame()
    }

    private func clearNotificationObservers() {
        let center = NotificationCenter.default
        for observer in notificationObservers {
            center.removeObserver(observer)
        }
        notificationObservers.removeAll()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let window else { return super.hitTest(point) }

        let local = convert(point, from: superview)
        let layoutDelta = window.frame.height - window.contentLayoutRect.height
        let band = layoutDelta > 1 ? layoutDelta : 28
        let fromTop = isFlipped ? local.y - bounds.minY : bounds.maxY - local.y
        if TitlebarPassthroughLayout.passesToSystem(
            x: local.x,
            fromTop: fromTop,
            detailMinX: detailMinX,
            titleRowHeight: max(1, titleRowHeight),
            systemBandHeight: band
        ) {
            // Sidebar band: return nil so the system titlebar handles drag and the buttons.
            if local.x < detailMinX {
                return nil
            }
            // Title/search row: frost, the page scroll view under it, and
            // scroll-edge pockets pass through so the system can drag and
            // double-click zoom. A real hit (including the SwiftUI host that
            // owns the back button) keeps the click.
            let hit = hitHosted(atWrapperPoint: local)
            if let hit, TitlebarPassthroughLayout.isDecoration(hit) {
                return nil
            }
            return hit
        }

        let hit = hitHosted(atWrapperPoint: local)
        return hit ?? super.hitTest(point)
    }

    /// `NSView.hitTest` wants a point in the receiver's superview. At idle the
    /// stage and container fill this view, so the convert is a no-op.
    private func hitHosted(atWrapperPoint local: NSPoint) -> NSView? {
        guard let hosted else { return nil }
        let point = hosted.superview.map { $0.convert(local, from: self) } ?? local
        return hosted.hitTest(point)
    }
}

/// Layer-backed parent for `ZoomScaleContainer`. Always fills the passthrough
/// wrapper and is never transformed, so container `layer.position` lives in
/// a coordinate space that matches the window content bounds. The wrapper
/// itself stays not layer-backed.
private final class ZoomScaleStage: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        if layer?.masksToBounds == true {
            layer?.masksToBounds = false
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Holds the hosted SwiftUI view. During zoom its frame stays pinned and
/// only this view's layer is scaled; `hosted.layer` is not mutated.
private final class ZoomScaleContainer: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        if layer?.masksToBounds == true {
            layer?.masksToBounds = false
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}


enum TitlebarPassthroughLayout {
    static func passesToSystem(
        x: CGFloat,
        fromTop: CGFloat,
        detailMinX: CGFloat,
        titleRowHeight: CGFloat,
        systemBandHeight: CGFloat
    ) -> Bool {
        guard fromTop >= 0 else { return false }
        if x < detailMinX {
            return fromTop <= systemBandHeight
        }
        return fromTop <= titleRowHeight
    }

    static func isDecoration(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let v = current {
            let name = NSStringFromClass(type(of: v))
            if v is NSControl || v is NSTextView || name.contains("AppKitTextField") {
                return false
            }
            if v is NSVisualEffectView || v is NSClipView || v is NSScrollView || v is NSScroller {
                return true
            }
            if name.contains("NSScrollPocket") || name.contains("BackdropView") || name.contains("WithinWindowFrost") {
                return true
            }
            // Keep-alive pages each live in their own NSHostingView. On the
            // library page that host's table sits below the 32pt top safe area,
            // so the upper title row hits the page host itself. It is page
            // background, not a control: let the system title bar zoom.
            if isKeepAlivePageHost(v) {
                return true
            }
            if isHostingBoundary(v.superview) { return false }
            current = v.superview
        }
        return false
    }

    /// A per-page `NSHostingView` mounted directly in `KeepAlivePageContainer`.
    /// The root window hosting view (which owns the title-row back / plus
    /// buttons) is not a child of that container, so it still keeps its clicks.
    private static func isKeepAlivePageHost(_ view: NSView) -> Bool {
        guard view.superview is KeepAlivePageContainer else { return false }
        return NSStringFromClass(type(of: view)).contains("NSHostingView")
    }

    private static func isHostingBoundary(_ view: NSView?) -> Bool {
        guard let view else { return true }
        if view is TitlebarPassthroughContentView || view is ZoomScaleStage || view is ZoomScaleContainer {
            return true
        }
        let name = NSStringFromClass(type(of: view))
        return name.contains("AppKitWindowHostingView") || name.contains("NSHostingView")
    }
}
