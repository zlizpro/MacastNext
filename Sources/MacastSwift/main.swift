import Foundation
import AppKit

// Entry point: `Macast V2 --cli` runs headless (like Macast's `macast-cli`), otherwise the
// SwiftUI menu bar app starts.
let cliArgs = CommandLine.arguments

func printVersion() {
    let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.1"
    print("Macast V2 \(v)")
}

if cliArgs.contains("--version") || cliArgs.contains("-v") {
    printVersion()
    exit(0)
}
if cliArgs.contains("--help") || cliArgs.contains("-h") {
    print("""
    Macast V2 — DLNA / NVA（哔哩必连）/ Google Cast 投屏接收

    Usage:
      Macast V2                 launch the menu bar app (default)
      Macast V2 --cli           headless service, no menu bar icon / settings window (Ctrl+C to stop)
      Macast V2 --version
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
