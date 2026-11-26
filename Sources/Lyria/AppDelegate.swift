import AppKit

extension Notification.Name {
    /// Posted when Dock re-activates Lyria with no visible windows (legacy fallback).
    static let lyriaOpenMainWindow = Notification.Name("lyria.openMainWindow")
}

enum LyriaSceneID {
    static let main = "main"
}

/// Keeps the process alive after the last window closes so system Now Playing can keep controlling playback.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Injected from the main `Window` via `openWindow`. Survives after the window is closed.
    /// Prefer `presentMainWindow()` so miniaturized windows are restored instead of duplicated.
    var openMainWindow: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        // Minimized windows report hasVisibleWindows == false; restoring them avoids a second Window.
        if !flag {
            presentMainWindow()
        }
        return true
    }

    /// Front an existing main window (including miniaturized); only create one if none remain.
    func presentMainWindow() {
        if let window = Self.existingMainWindow() {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        if let openMainWindow {
            openMainWindow()
        } else {
            NotificationCenter.default.post(name: .lyriaOpenMainWindow, object: nil)
        }
    }

    private static func existingMainWindow() -> NSWindow? {
        NSApp.windows.first { window in
            !(window is NSPanel)
                && window.canBecomeMain
                && (window.isVisible || window.isMiniaturized)
        }
    }
}
