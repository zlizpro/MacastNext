import SwiftUI
import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        // Ask once so error / new-version banners can be shown later (macOS prompt on first launch).
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        // Menu bar: our own NSStatusItem + NSPopover (StatusBarController) — SwiftUI's MenuBarExtra
        // status item stopped responding after playback state changes re-rendered its label.
        StatusBarController.shared.install()
        MainActor.assumeIsolated { AppModel.shared.applyAppearance() }
        installSignalHandlers()
        Task { @MainActor in AppModel.shared.startIfNeeded() }

        // 启动后静默检查并升级已安装插件（lvguo-core / live 等；不动主程序）
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            let updated = await PluginInstaller.shared.autoUpdateOutdatedPlugins()
            if !updated.isEmpty {
                Log.shared.info("plugin auto-update finished: \(updated.map(\.rawValue).joined(separator: ","))")
            }
        }

        // Sparkle 2 自动更新（appcast 按架构分 arm64 / x86_64）
        MainActor.assumeIsolated {
            SparkleUpdater.shared.start()
            SparkleUpdater.shared.automaticallyChecksForUpdates = AppModel.shared.settings.autoCheckUpdate
        }
        let dbg = ProcessInfo.processInfo.environment["MACASTSWIFT_DEBUG"] ?? ""
        if dbg.contains("checkupdates") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated { SparkleUpdater.shared.checkForUpdates() }
            }
        }
        // Test hook: opensettings — open the settings window shortly after launch.
        if dbg.contains("opensettings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                Task { @MainActor in SettingsWindowController.shared.show() }
            }
        }
        // Test hook: menupanel — show MenuBarView in a plain window (for screenshots when the status item is hidden)
        if dbg.contains("menupanel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                let hc = NSHostingController(rootView: MenuBarView().environmentObject(AppModel.shared))
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 420),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
                w.title = "MenuPanelTest"
                w.contentViewController = hc
                let fit = hc.view.fittingSize
                w.setContentSize(NSSize(width: 320, height: max(200, fit.height)))
                w.center()
                w.makeKeyAndOrderFront(nil)
                Log.shared.info("debug: menupanel window shown size=\(fit)")
            }
        }
        // Test hook: statustest — open the popover programmatically and log whether it showed.
        if dbg.contains("statustest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                Task { @MainActor in
                    StatusBarController.shared.showPopover()
                    let shown = StatusBarController.shared.isPopoverShown
                    let wins = NSApp.windows.filter { $0.isVisible }.map { "\($0.className) \($0.frame)" }
                    Log.shared.info("debug: statustest popoverShown=\(shown) visibleWindows=\(wins)")
                }
            }
        }
        // Test hook: glyphtest — write the active menu bar image to the scratch dir for inspection.
        if dbg.contains("glyphtest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                let out = NSHomeDirectory() + "/.hermes/cache/scratch/macast_v2_glyph.png"
                let style = SettingsStore.shared.settings.menuBarIconStyle
                let img = AppIcon.menuBarImage(style: style)
                if let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: out))
                    Log.shared.info("debug: glyphtest style=\(style) isTemplate=\(img.isTemplate) wrote \(out)")
                }
            }
        }
    }

    /// Covers Cmd+Q / AppleScript quit / Dock-less logout paths that go through NSApp.terminate.
    func applicationWillTerminate(_ notification: Notification) {
        Log.shared.info("applicationWillTerminate → cleanup")
        MainActor.assumeIsolated { AppModel.shared.stopSync() }
    }

    /// Clean up the mpv child process and send ssdp:byebye when killed by pkill/SIGTERM.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler {
                Log.shared.info("signal \(sig) → cleanup & exit")
                Task { @MainActor in
                    AppModel.shared.stopSync()
                    exit(0)
                }
            }
            src.resume()
            signalSources.append(src)
        }
    }
}

/// App icon — Macast V2's own design (screen + cast arcs + V2 badge), shipped as AppIcon.icns in
/// the bundle Resources. Source: Design/icon-a.html (1024 PNG → iconset → iconutil).
enum AppIcon {
    static var image: NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp?.applicationIconImage ?? NSImage(systemSymbolName: "tv", accessibilityDescription: AppIdentity.name)
    }

    /// Menu bar status item image: "color" uses the app icon; "template" is a vector glyph
    /// (screen outline + cast dot/arcs) that adapts to light/dark menu bars.
    static func menuBarImage(style: String) -> NSImage {
        if style == "template" { return templateGlyph() }
        guard let base = image?.copy() as? NSImage else { return templateGlyph() }
        base.size = NSSize(width: 18, height: 18)
        base.isTemplate = false
        return base
    }

    /// Monochrome 22×22 template glyph matching the app icon motif, drawn edge-to-edge.
    /// (18×18 with margins read as "too small"; 18×18 filled still looked small → 22×22.)
    /// Cached: the label closure runs on every AppModel publish; hand SwiftUI one stable image.
    static func templateGlyph() -> NSImage { glyphOnce }

    private static let glyphOnce: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.7)
            ctx.setLineCap(.round)
            // screen outline — fills the whole 18pt canvas (the menu bar is full on this Mac;
            // item width = image width + 8, so 18 → 26pt is the widest item that reliably fits:
            // 20×20 (28) and 22×22 (30) were dropped by the system)
            let screen = CGRect(x: 0.9, y: 1.0, width: 16.2, height: 16.0)
            ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 3.6, cornerHeight: 3.6, transform: nil))
            ctx.strokePath()
            // cast dot + arcs anchored inside the screen's lower-left corner
            let o = CGPoint(x: 5.1, y: 6.2)
            ctx.fillEllipse(in: CGRect(x: o.x - 1.6, y: o.y - 1.6, width: 3.2, height: 3.2))
            for r in [4.0, 6.6] as [CGFloat] {
                ctx.addArc(center: o, radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false)
                ctx.strokePath()
            }
            return true
        }
        img.isTemplate = true
        return img
    }()
}
