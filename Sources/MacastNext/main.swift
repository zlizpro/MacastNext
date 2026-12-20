import Foundation
import AppKit

// Entry point: `幕投 --cli` runs headless (like Macast's `macast-cli`), otherwise the
// SwiftUI menu bar app starts.
// 0.3.2: internal rename MacastSwift → MacastNext (data/cache dirs) — migrate once before anything
// reads the settings store.
LegacyMigration.run()

let cliArgs = CommandLine.arguments

func printVersion() {
    let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3.2"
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
