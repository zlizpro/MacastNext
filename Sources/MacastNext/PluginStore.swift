//
//  PluginStore.swift
//  MacastNext
//
//  按需下载插件（与檐雀 EavesSparrow 共用同一份插件目录与 Release 资产）：
//    lvguo-core : 果多取流核心 dylib（GPL-3.0, Amor5207/lvguo-core）
//    live       : 电视直播 CLI eaves-live（自动发现/验证 IPTV 源）
//  插件目录：~/Library/Application Support/MacastNext/Plugins/<id>/
//  目录清单：https://zlizpro.github.io/eaves-sparrow/plugins.json
//

import Foundation
import Combine
import CryptoKit

enum PluginKind: String, CaseIterable, Identifiable, Sendable {
    case lvguoCore = "lvguo-core"
    case live = "live"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .lvguoCore: return L.t("果多取流核心 (lvguo-core)", "GuoDuo core (lvguo-core)")
        case .live: return L.t("电视直播 (live)", "Live TV")
        }
    }
}

struct PluginCatalogEntry: Codable, Sendable {
    var version: String
    var minAppVersion: String
    var url: String
    var sha256: String
    var size: Int?
}

struct PluginManifest: Codable, Sendable {
    var id: String
    var version: String
    var minAppVersion: String?
    var name: String?
}

func pluginVersionAtLeast(_ a: String, _ b: String) -> Bool {
    let pa = a.split(separator: ".").map { Int($0) ?? 0 }
    let pb = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(pa.count, pb.count) {
        let x = i < pa.count ? pa[i] : 0
        let y = i < pb.count ? pb[i] : 0
        if x != y { return x > y }
    }
    return true
}

final class PluginStore: @unchecked Sendable {
    static let shared = PluginStore()

    let baseDir: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/MacastNext/Plugins", isDirectory: true)

    /// 插件目录：默认 GitHub Pages（与檐雀共用）；测试可用环境变量 MACAST_PLUGIN_CATALOG_URL
    /// 或 Plugins/catalog-override.txt（一行 URL）指向本地服务器。
    static var catalogURL: URL {
        if let s = ProcessInfo.processInfo.environment["MACAST_PLUGIN_CATALOG_URL"], let u = URL(string: s) {
            return u
        }
        let override = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacastNext/Plugins/catalog-override.txt")
        if let s = try? String(contentsOf: override, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           !s.isEmpty, let u = URL(string: s) {
            return u
        }
        return URL(string: "https://zlizpro.github.io/eaves-sparrow/plugins.json")!
    }

    func dir(for kind: PluginKind) -> URL {
        baseDir.appendingPathComponent(kind.rawValue, isDirectory: true)
    }

    var liveBinaryURL: URL { dir(for: .live).appendingPathComponent("eaves-live") }

    func isInstalled(_ kind: PluginKind) -> Bool {
        let fm = FileManager.default
        switch kind {
        case .lvguoCore:
            return fm.fileExists(atPath: dir(for: .lvguoCore).appendingPathComponent(LvguoCoreStore.dylibName).path)
        case .live:
            return fm.isExecutableFile(atPath: liveBinaryURL.path)
        }
    }

    func installedVersion(_ kind: PluginKind) -> String? {
        let manURL = dir(for: kind).appendingPathComponent("manifest.json")
        guard let d = try? Data(contentsOf: manURL),
              let m = try? JSONDecoder().decode(PluginManifest.self, from: d) else { return nil }
        return m.version
    }
}

enum PluginInstallState: Equatable {
    case idle
    case downloading(Double)     // 0...1，未知进度为 -1
    case installing
    case failed(String)
}

enum PluginInstallError: LocalizedError {
    case badURL
    case noEntry
    case httpError(Int)
    case shaMismatch
    case unzipFailed
    case unsafeArchive
    case badManifest
    case tooOldApp(need: String)

    var errorDescription: String? {
        switch self {
        case .badURL: return L.t("插件地址无效", "Invalid plugin URL")
        case .noEntry: return L.t("插件列表里没有这个插件", "This plugin is not in the plugin catalog")
        case .httpError(let c): return L.t("下载失败（HTTP \(c)）", "Download failed (HTTP \(c))")
        case .shaMismatch: return L.t("校验失败（sha256 不匹配）", "Verification failed (sha256 mismatch)")
        case .unzipFailed: return L.t("解压失败", "Failed to unzip plugin")
        case .unsafeArchive: return L.t("插件包内容不安全", "Unsafe plugin archive")
        case .badManifest: return L.t("插件清单无效", "Invalid plugin manifest")
        case .tooOldApp(let need): return L.t("需要更新幕投（需要 v\(need) 及以上）", "Please update 幕投 (needs v\(need) or later)")
        }
    }
}

@MainActor
final class PluginInstaller: ObservableObject {
    static let shared = PluginInstaller()

    @Published var states: [PluginKind: PluginInstallState] = [:]
    @Published var installed: [PluginKind: String] = [:]
    @Published var outdated: [PluginKind: String] = [:]
    private var busy: Set<PluginKind> = []
    private let fm = FileManager.default

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    private init() {
        refresh()
    }

    func state(_ kind: PluginKind) -> PluginInstallState { states[kind] ?? .idle }

    func clearFailure(_ kind: PluginKind) {
        if case .failed = state(kind) { states[kind] = .idle }
    }

    func refresh() {
        installed = [:]
        for k in PluginKind.allCases where PluginStore.shared.isInstalled(k) {
            installed[k] = PluginStore.shared.installedVersion(k) ?? "?"
        }
    }

    private func catalog() async throws -> [String: PluginCatalogEntry] {
        var req = URLRequest(url: PluginStore.catalogURL)
        req.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode([String: PluginCatalogEntry].self, from: data)
    }

    private func downloadFile(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        final class Delegate: NSObject, URLSessionDownloadDelegate {
            let onProgress: @Sendable (Double) -> Void
            var continuation: CheckedContinuation<URL, Error>?
            init(onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }
            func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
                if totalBytesExpectedToWrite > 0 {
                    onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
                } else {
                    onProgress(-1)
                }
            }
            func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
                let tmp = fmTmp.appendingPathComponent("plugin-\(UUID().uuidString).zip")
                try? FileManager.default.removeItem(at: tmp)
                do {
                    try FileManager.default.moveItem(at: location, to: tmp)
                    continuation?.resume(returning: tmp)
                } catch {
                    continuation?.resume(throwing: error)
                }
                continuation = nil
            }
            func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
                if let error {
                    continuation?.resume(throwing: error)
                    continuation = nil
                }
            }
        }
        let delegate = Delegate(onProgress: progress)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: queue)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { cont in
            delegate.continuation = cont
            session.downloadTask(with: url).resume()
        }
    }

    /// 下载（带进度）→ sha256 校验 → 解压 → 校验 manifest/minAppVersion → 落盘到 Plugins/<id>/
    func install(_ kind: PluginKind) async {
        guard !busy.contains(kind) else { return }
        busy.insert(kind)
        defer { busy.remove(kind) }
        states[kind] = .downloading(-1)
        do {
            let cat = try await catalog()
            guard let entry = cat[kind.rawValue] else { throw PluginInstallError.noEntry }
            guard let url = URL(string: entry.url), url.scheme?.hasPrefix("http") == true else {
                throw PluginInstallError.badURL
            }
            if !entry.minAppVersion.isEmpty, !pluginVersionAtLeast(appVersion, entry.minAppVersion) {
                throw PluginInstallError.tooOldApp(need: entry.minAppVersion)
            }
            let tmp = try await downloadFile(from: url) { [weak self] p in
                Task { @MainActor in self?.states[kind] = .downloading(p) }
            }
            defer { try? fm.removeItem(at: tmp) }
            let data = try Data(contentsOf: tmp)
            if !entry.sha256.isEmpty {
                let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard hash.lowercased() == entry.sha256.lowercased() else { throw PluginInstallError.shaMismatch }
            }
            states[kind] = .installing
            let work = fm.temporaryDirectory.appendingPathComponent("macast-plugin-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: work) }
            let zipURL = work.appendingPathComponent("plugin.zip")
            try data.write(to: zipURL)
            let extract = work.appendingPathComponent("x", isDirectory: true)
            try fm.createDirectory(at: extract, withIntermediateDirectories: true)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", zipURL.path, extract.path]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw PluginInstallError.unzipFailed }

            let manURL = extract.appendingPathComponent("manifest.json")
            guard let md = try? Data(contentsOf: manURL),
                  let man = try? JSONDecoder().decode(PluginManifest.self, from: md),
                  man.id == kind.rawValue else { throw PluginInstallError.badManifest }
            if let reqV = man.minAppVersion, !reqV.isEmpty, !pluginVersionAtLeast(appVersion, reqV) {
                throw PluginInstallError.tooOldApp(need: reqV)
            }

            let dest = PluginStore.shared.dir(for: kind)
            try? fm.removeItem(at: dest)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: extract, to: dest)
            if kind == .live {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: PluginStore.shared.liveBinaryURL.path)
            }
            refresh()
            states[kind] = .idle
            outdated[kind] = nil
            Log.shared.info("plugin installed: \(kind.rawValue) v\(installed[kind] ?? "?") → \(dest.path)")
            afterInstall(kind)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            states[kind] = .failed(msg)
            Log.shared.error("plugin install failed (\(kind.rawValue)): \(msg)")
        }
    }

    /// 确保 live 插件存在且支持 discover：缺失→自动安装；版本 < 1.1.0 → 自动更新到目录最新版。
    /// 返回 true 表示可以启动 discover。
    func ensureLivePluginReady() async -> Bool {
        let store = PluginStore.shared
        if !store.isInstalled(.live) {
            await install(.live)
            return store.isInstalled(.live)
        }
        let cur = store.installedVersion(.live) ?? "0"
        let minRequired = "1.1.0"
        do {
            let cat = try await catalog()
            if let entry = cat["live"], !pluginVersionAtLeast(cur, entry.version) {
                Log.shared.info("live plugin outdated v\(cur) → updating to v\(entry.version)")
                await install(.live)
                let now = store.installedVersion(.live) ?? "0"
                Log.shared.info("live plugin updated: v\(cur) → v\(now) (catalog v\(entry.version))")
                return pluginVersionAtLeast(now, minRequired)
            }
        } catch {
            Log.shared.info("live plugin update check failed (using v\(cur)): \(error.localizedDescription)")
        }
        return pluginVersionAtLeast(cur, minRequired)
    }

    /// 装完后的联动
    private func afterInstall(_ kind: PluginKind) {
        switch kind {
        case .lvguoCore:
            if AppModel.shared.settings.guoduoEnabled {
                AppModel.shared.castPluginDidChange()
            } else {
                AppModel.shared.setGuoduo(true)
            }
        case .live:
            AppModel.shared.setLive(true)
        }
    }

    func uninstall(_ kind: PluginKind) {
        let dest = PluginStore.shared.dir(for: kind)
        try? fm.removeItem(at: dest)
        states[kind] = .idle
        outdated[kind] = nil
        refresh()
        Log.shared.info("plugin uninstalled: \(kind.rawValue)")
        switch kind {
        case .lvguoCore:
            if AppModel.shared.settings.castReceiveEnabled {
                AppModel.shared.castPluginDidChange()
            } else {
                AppModel.shared.setGuoduo(false)
            }
        case .live:
            AppModel.shared.setLive(false)
        }
    }
}

private let fmTmp: URL = FileManager.default.temporaryDirectory
