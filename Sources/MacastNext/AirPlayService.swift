import Foundation

/// AirPlay / screen-mirroring receiver via **UxPlay** (open-source AirPlay2 mirror + audio server,
/// GPLv3 — https://github.com/FDH2/UxPlay), run as a sidecar process like cast-receiver.
///
/// Binary lookup order: bundle `Contents/Resources/bin/uxplay`, `~/dev/uxplay-src/uxplay`,
/// `/opt/homebrew/bin/uxplay`, `/usr/local/bin/uxplay`. (UxPlay links to Homebrew's GStreamer
/// stack, so it is not bundled in the app for now — it is optional and off by default.)
final class AirPlayService {
    private var proc: Process?
    private(set) var running = false
    private var desiredName: String?              // non-nil while AirPlay should be running
    private var restartItem: DispatchWorkItem?
    private var recentExits: [Date] = []

    static func resolveBinary() -> String? {
        let home = NSHomeDirectory()
        var candidates: [String] = []
        if let res = Bundle.main.resourceURL?.appendingPathComponent("bin/uxplay").path {
            candidates.append(res)
        }
        candidates.append(home + "/dev/uxplay-src/uxplay")
        candidates.append("/opt/homebrew/bin/uxplay")
        candidates.append("/usr/local/bin/uxplay")
        for c in candidates where FileManager.default.isExecutableFile(atPath: c) { return c }
        return nil
    }

    static var isAvailable: Bool { resolveBinary() != nil }

    /// UxPlay's AirPlay-audio metadata text file (-md) and cover-art file (-ca).
    static var metaPath: String {
        NSHomeDirectory() + "/Library/Application Support/MacastNext/airplay_meta.txt"
    }
    static var coverPath: String {
        NSHomeDirectory() + "/Library/Application Support/MacastNext/airplay_cover.art"
    }

    /// Launch uxplay advertising `name` as the AirPlay receiver name (restarts if it dies).
    func start(name: String) {
        desiredName = name
        recentExits.removeAll()
        restartItem?.cancel()
        restartItem = nil
        launch(name: name)
    }

    private func launch(name: String) {
        if let old = proc {
            proc = nil
            running = false
            if old.isRunning { old.terminate() }
        }
        guard let bin = Self.resolveBinary() else {
            Log.shared.error("AirPlay (uxplay) binary not found — bundle Resources/bin/uxplay, ~/dev/uxplay-src/uxplay, /opt/homebrew/bin/uxplay")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        let workDir = NSHomeDirectory() + "/Library/Application Support/MacastNext"
        p.currentDirectoryURL = URL(fileURLWithPath: workDir)
        // -n name : AirPlay receiver name   -nh : don't append "@hostname"
        // -vsync no : recommended on macOS (timestamp sync drops frames there)
        // -md <file>: write AirPlay audio metadata ("Title: …/Artist: …/Album: …") to a text file
        // -ca <file>: write AirPlay audio cover art bytes to a file (UxPlay needs both to exist
        //             and be writable before launch; our AudioWindow watches them)
        for f in [Self.metaPath, Self.coverPath] {
            if !FileManager.default.fileExists(atPath: f) {
                try? FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent,
                                                         withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: f, contents: Data())
            }
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f)
        }
        p.arguments = ["-n", name, "-nh", "-vsync", "no", "-md", Self.metaPath, "-ca", Self.coverPath]
        // bundled runtime (Resources/gstreamer-1.0 + Resources/bin/gst-plugin-scanner):
        // point GStreamer at our own plugins + scanner, and keep its registry in a writable cache
        if let resPath = Bundle.main.resourceURL?.path, bin.hasPrefix(resPath) {
            let pluginDir = resPath + "/gstreamer-1.0"
            let scanner = resPath + "/bin/gst-plugin-scanner"
            if FileManager.default.fileExists(atPath: pluginDir) {
                var env = ProcessInfo.processInfo.environment
                env["GST_PLUGIN_SYSTEM_PATH"] = pluginDir
                if FileManager.default.isExecutableFile(atPath: scanner) { env["GST_PLUGIN_SCANNER"] = scanner }
                let cacheDir = NSHomeDirectory() + "/Library/Caches/com.zliz.macastnext"
                try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
                env["GST_REGISTRY"] = cacheDir + "/gst-registry.bin"
                p.environment = env
            }
        }
        let logPath = NSHomeDirectory() + "/Library/Logs/uxplay.log"
        FileManager.default.createFile(atPath: logPath, contents: nil)
        if let fh = FileHandle(forWritingAtPath: logPath) {
            p.standardOutput = fh
            p.standardError = fh
        } else {
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
        }
        p.terminationHandler = { [weak self] proc in
            Log.shared.info("AirPlay (uxplay) exited status=\(proc.terminationStatus)")
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.proc === proc { self.proc = nil; self.running = false }
                self.scheduleRestartIfDesired()
            }
        }
        do {
            try p.run()
            proc = p
            running = true
            Log.shared.info("AirPlay (uxplay) started pid=\(p.processIdentifier) bin=\(bin) name=\(name)")
        } catch {
            Log.shared.error("AirPlay (uxplay) launch failed: \(error.localizedDescription)")
            scheduleRestartIfDesired()
        }
    }

    /// UxPlay occasionally exits by itself (status 0 after a client session) — bring it back
    /// while AirPlay is enabled, like the mpv engine auto-restart. Give up after 5 exits/min.
    private func scheduleRestartIfDesired() {
        guard let name = desiredName, proc == nil else { return }
        let now = Date()
        recentExits = recentExits.filter { now.timeIntervalSince($0) < 60 } + [now]
        if recentExits.count > 5 {
            Log.shared.error("AirPlay (uxplay) keeps exiting (\(recentExits.count)/min) — giving up")
            desiredName = nil
            return
        }
        restartItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, let n = self.desiredName, self.proc == nil else { return }
            Log.shared.info("AirPlay (uxplay) exited unexpectedly — restarting")
            self.launch(name: n)
        }
        restartItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: item)
    }

    func stop() {
        desiredName = nil
        restartItem?.cancel()
        restartItem = nil
        guard let p = proc else { return }
        proc = nil
        running = false
        if p.isRunning { p.terminate() }
        Log.shared.info("AirPlay (uxplay) stopped")
    }
}
