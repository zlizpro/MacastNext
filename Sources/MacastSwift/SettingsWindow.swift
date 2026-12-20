import SwiftUI
import AppKit

/// Own settings window. The SwiftUI `Settings` scene + `SettingsLink` does not open reliably
/// from a MenuBarExtra popover in an LSUIElement app (nothing appears / window stays behind),
/// so the menu's 设置… button calls this controller instead.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let root = SettingsView().environmentObject(AppModel.shared)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
                             styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = L.t("\(AppIdentity.zhName) 设置", "\(AppIdentity.enName) Settings")
            w.contentViewController = hosting
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 620, height: 520))
            w.center()
            w.setFrameAutosaveName("MacastSettingsWindow")
            w.delegate = self
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
