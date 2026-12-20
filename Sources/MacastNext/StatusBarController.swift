import AppKit
import SwiftUI

/// Menu bar status item + popover, managed by hand instead of SwiftUI's `MenuBarExtra` scene.
///
/// Why: with `MenuBarExtra` the status item kept getting torn down by the system right after
/// launch — MenuBarAgent log: "Workspace state did change: BG-Active[40] --> XX-None[0]
/// (assertion dropped)" — leaving a menu bar icon that does nothing when clicked (worse, it
/// vanished after closing the player window). A plain `NSStatusItem` (proven stable in a bare
/// test process) + `NSPopover` hosting `MenuBarView` avoids that and lets us swap the glyph
/// in place whenever `menuBarIconStyle` changes.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    static let shared = StatusBarController()

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var hosting: NSHostingController<AnyView>?
    private var lastStyle = ""
    private var lastCloseDate = Date.distantPast

    /// `.transient` closes the popover on the mouse-down of a click on the status item; without
    /// this guard the button action (mouse-up) would immediately re-open it, so the icon could
    /// never close the panel.
    func popoverDidClose(_ notification: Notification) { lastCloseDate = Date() }

    func install() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "MacastNextStatusItem"
        if let b = item.button {
            b.image = AppIcon.menuBarImage(style: AppModel.shared.settings.menuBarIconStyle)
            b.imagePosition = .imageOnly
            b.toolTip = AppIdentity.name
            b.target = self
            b.action = #selector(togglePopover(_:))
        }
        statusItem = item
        lastStyle = AppModel.shared.settings.menuBarIconStyle

        hosting = NSHostingController(rootView: AnyView(MenuBarView().environmentObject(AppModel.shared)))
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: 320, height: 400)

        Log.shared.info("statusbar installed (manual NSStatusItem, length=\(item.length))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self, let w = self.statusItem?.button?.window else { return }
            Log.shared.info("statusbar window frame=\(w.frame) onscreen=\(w.occlusionState.contains(.visible))")
        }
    }

    /// Re-read the glyph when the `menuBarIconStyle` setting changes (template / color).
    func refreshIcon() {
        let style = AppModel.shared.settings.menuBarIconStyle
        guard style != lastStyle, let b = statusItem?.button else { return }
        lastStyle = style
        b.image = AppIcon.menuBarImage(style: style)
        Log.shared.info("statusbar icon → \(style)")
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if Date().timeIntervalSince(lastCloseDate) > 0.3 {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem?.button else { return }
        // let the SwiftUI content settle to its natural height (state dependent sections)
        hosting?.view.layoutSubtreeIfNeeded()
        if let fit = hosting?.view.fittingSize, fit.height > 0 {
            popover.contentSize = NSSize(width: 320, height: fit.height)
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        if let w = popover.contentViewController?.view.window {
            Log.shared.info("statusbar popover shown=\(popover.isShown) win=\(w.className) frame=\(w.frame) visible=\(w.isVisible)")
        } else {
            Log.shared.info("statusbar popover shown=\(popover.isShown) (no window)")
        }
    }

    func closePopover() {
        if popover.isShown { popover.performClose(nil) }
    }

    var isPopoverShown: Bool { popover.isShown }
}
