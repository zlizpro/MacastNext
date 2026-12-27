import Foundation
import AppKit
import Darwin

// Entry point: `幕投 --cli` runs headless (like Macast's `macast-cli`), otherwise the
// SwiftUI menu bar app starts.
// A write()/send() to a socket whose peer already went away raises SIGPIPE (default: terminate).
// Our HTTP server, mpv IPC and NVA sockets all write to network peers → ignore it process-wide.
signal(SIGPIPE, SIG_IGN)

// 0.8.2: internal rename MacastSwift → MacastNext (data/cache dirs) — migrate once before anything
// reads the settings store.
LegacyMigration.run()
configureMacPluginKit()

let cliArgs = CommandLine.arguments

func printVersion() {
    let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.8.25"
    print("\(AppIdentity.name) \(v)")
}

if cliArgs.contains("--version") || cliArgs.contains("-v") {
    printVersion()
    exit(0)
}
if cliArgs.contains("--help") || cliArgs.contains("-h") {
    print("""
    \(AppIdentity.name) — DLNA / NVA（哔哩必连）/ Google Cast 投屏接收

    Usage:
      \(AppIdentity.name)                launch the menu bar app (default)
      \(AppIdentity.name) --cli          headless service, no menu bar icon / settings window (Ctrl+C to stop)
      \(AppIdentity.name) --version
    """)
    exit(0)
}
if cliArgs.contains("--cli") || cliArgs.contains("--headless") {
    CLIRunner.run()
} else {
    // Menu bar app: plain NSApplication + AppDelegate (no SwiftUI App scene — its MenuBarExtra
    // status item kept being torn down by the system; StatusBarController owns the item now).
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
