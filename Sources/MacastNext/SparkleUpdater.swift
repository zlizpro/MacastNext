import Foundation
import Sparkle

/// Sparkle 2 自动更新封装（appcast 按架构分：appcast-arm64.xml / appcast-x86_64.xml）。
/// 更新私钥：~/.config/macastnext/sparkle_private_key（EdDSA）；公钥在 Info.plist SUPublicEDKey。
@MainActor
final class SparkleUpdater {
    static let shared = SparkleUpdater()

    private var controller: SPUStandardUpdaterController?

    private init() {}

    private func ensureStarted() -> SPUStandardUpdaterController {
        if let c = controller { return c }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        controller = c
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? "-"
        Log.shared.info("updater: Sparkle started (autoCheck=\(c.updater.automaticallyChecksForUpdates), feed=\(feed))")
        return c
    }

    /// 幂等启动；正常 GUI 启动时由 AppDelegate 调用（--cli 不启动）。
    func start() {
        _ = ensureStarted()
    }

    var automaticallyChecksForUpdates: Bool {
        get { ensureStarted().updater.automaticallyChecksForUpdates }
        set {
            ensureStarted().updater.automaticallyChecksForUpdates = newValue
            Log.shared.info("updater: automaticallyChecksForUpdates=\(newValue)")
        }
    }

    func checkForUpdates() {
        Log.shared.info("updater: checkForUpdates()")
        ensureStarted().checkForUpdates(nil)
    }
}
