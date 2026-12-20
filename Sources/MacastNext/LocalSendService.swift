import Foundation
import Darwin
import CryptoKit
import Security

/// LocalSend v2 compatible file-transfer receiver (protocol: github.com/localsend/protocol).
///
/// - Discovery: UDP multicast 224.0.0.167:53317 (we answer `announce:true` with our device info
///   and send our own announcement at start; `"protocol":"http"` so peers use plain HTTP)
/// - Upload API (HTTP, port 53317 or next free port), JSON device info:
///     GET  /api/localsend/v2/info
///     POST /api/localsend/v2/register
///     POST /api/localsend/v2/prepare-upload  → {sessionId, files:{fileId: token}}
///     POST /api/localsend/v2/upload?sessionId=&fileId=&token=   (raw file body, streamed to a
///          temp file by HTTPServer for large bodies)
///     POST /api/localsend/v2/cancel?sessionId=
/// Files land in ~/Downloads/幕投/ (FileInbox).
final class LocalSendService {
    static let multicastGroup = "224.0.0.167"
    static let defaultPort: UInt16 = 53317

    private var http: HTTPServer?
    private var udpSock: Int32 = -1
    private var running = false
    private var alias: String
    private let fingerprint: String
    private(set) var port: UInt16 = 0

    /// Called on the main queue when a whole session finished: (#files, bytes, sender alias).
    var onFilesReceived: ((Int, Int64, String) -> Void)?
    /// Called on the main queue when a sender asks to upload (alias, file count).
    var onIncoming: ((String, Int) -> Void)?
    /// Called on the main queue when a text message arrived (sender alias, text).
    var onMessage: ((String, String) -> Void)?

    private struct Pending {
        let fileName: String
        let size: Int64
        let sha256: String?
        let token: String
    }
    private struct Session {
        let alias: String
        let peer: String
        var files: [String: Pending]
        var done: Set<String> = []
        var bytes: Int64 = 0
    }
    private var sessions: [String: Session] = [:]
    private let sessionsLock = NSLock()

    init(alias: String, fingerprint: String) {
        self.alias = alias
        self.fingerprint = fingerprint
    }

    func updateAlias(_ name: String) {
        alias = name
        if running { sendMulticast(announce: true) }
    }

    // MARK: - lifecycle

    func start() {
        guard !running else { return }
        let srv = HTTPServer(serverHeader: "Darwin MacastNext LocalSend") { [weak self] req in
            self?.handle(req) ?? HTTPResponse(status: 500)
        }
        var started = false
        var tryPort = Self.defaultPort
        for _ in 0..<12 {
            do {
                try srv.start(preferredPort: tryPort)
                started = true
                break
            } catch {
                tryPort = tryPort >= 53317 && tryPort < 53328 ? tryPort + 1 : 0
            }
        }
        guard started else {
            Log.shared.error("LocalSend: could not start HTTP server")
            return
        }
        http = srv
        port = srv.port
        running = true
        setupUDP()
        sendMulticast(announce: true)
        Log.shared.info("LocalSend started: port=\(port) alias=\(alias) fingerprint=\(fingerprint.prefix(8))")
    }

    func stop() {
        guard running else { return }
        running = false
        http?.stop()
        http = nil
        if udpSock >= 0 {
            close(udpSock)
            udpSock = -1
        }
        sessionsLock.lock()
        sessions.removeAll()
        sessionsLock.unlock()
        port = 0
        Log.shared.info("LocalSend stopped")
    }

    // MARK: - UDP discovery

    private func setupUDP() {
        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(sock, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Self.defaultPort.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY
        let br = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(sock, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard br == 0 else {
            Log.shared.info("LocalSend: UDP bind 53317 failed errno=\(errno) — multicast discovery off")
            close(sock)
            return
        }
        func join(_ ifaceAddr: in_addr) {
            var m = ip_mreq()
            inet_pton(AF_INET, Self.multicastGroup, &m.imr_multiaddr)
            m.imr_interface = ifaceAddr
            setsockopt(sock, IPPROTO_IP, IP_ADD_MEMBERSHIP, &m, socklen_t(MemoryLayout<ip_mreq>.size))
        }
        join(in_addr(s_addr: INADDR_ANY))
        for iface in getIPv4Interfaces() {
            var a = in_addr()
            if inet_pton(AF_INET, iface.ip, &a) == 1 { join(a) }
        }
        udpSock = sock
        Thread.detachNewThread { [weak self] in self?.udpLoop() }
    }

    private func udpLoop() {
        var buf = [UInt8](repeating: 0, count: 8192)
        while running {
            var from = sockaddr_in()
            var flen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) { p -> Int in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    recvfrom(udpSock, &buf, buf.count, 0, sa, &flen)
                }
            }
            if n <= 0 {
                if running { usleep(200_000) }
                continue
            }
            let data = Data(buf[0..<n])
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let fp = obj["fingerprint"] as? String ?? ""
            if fp == fingerprint { continue }                  // our own announcement
            guard (obj["announce"] as? Bool) == true else { continue }
            let peerIP = String(cString: inet_ntoa(from.sin_addr))
            let peerAlias = obj["alias"] as? String ?? "?"
            Log.shared.info("LocalSend: announce from \(peerIP) alias=\(peerAlias)")
            // reply via multicast (allowed by the spec as response transport)
            sendMulticast(announce: false)
            // + try the HTTP /register call for plain-HTTP peers
            if let pp = obj["port"] as? NSNumber, (obj["protocol"] as? String ?? "https") == "http" {
                postRegister(to: peerIP, port: UInt16(truncatingIfNeeded: pp.intValue))
            }
        }
    }

    private func postRegister(to ip: String, port p: UInt16) {
        guard let url = URL(string: "http://\(ip):\(p)/api/localsend/v2/register") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 2
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: deviceInfo(announce: nil))
        URLSession.shared.dataTask(with: req) { _, _, _ in }.resume()
    }

    private func deviceInfo(announce: Bool?) -> [String: Any] {
        var d: [String: Any] = [
            "alias": alias,
            "version": "2.0",
            "deviceModel": "Mac",
            "deviceType": "desktop",
            "fingerprint": fingerprint,
            "port": Int(port),
            "protocol": "http",
            "download": false,
        ]
        if let a = announce { d["announce"] = a }
        return d
    }

    private func sendMulticast(announce: Bool) {
        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { return }
        defer { close(sock) }
        var yes: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(sock, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        var laddr = sockaddr_in()
        laddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        laddr.sin_family = sa_family_t(AF_INET)
        laddr.sin_port = Self.defaultPort.bigEndian
        laddr.sin_addr.s_addr = INADDR_ANY
        _ = withUnsafePointer(to: &laddr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(sock, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        var ttl: UInt8 = 1
        setsockopt(sock, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        guard let json = try? JSONSerialization.data(withJSONObject: deviceInfo(announce: announce)) else { return }
        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = Self.defaultPort.bigEndian
        inet_pton(AF_INET, Self.multicastGroup, &dest.sin_addr)
        for iface in getIPv4Interfaces() {
            var ifaddr = in_addr()
            if inet_pton(AF_INET, iface.ip, &ifaddr) == 1 {
                setsockopt(sock, IPPROTO_IP, IP_MULTICAST_IF, &ifaddr, socklen_t(MemoryLayout<in_addr>.size))
            }
            json.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                _ = withUnsafePointer(to: &dest) { p in
                    p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        sendto(sock, base, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    // MARK: - HTTP API

    private func handle(_ req: HTTPRequest) -> HTTPResponse {
        switch (req.method, req.path) {
        case ("GET", "/api/localsend/v2/info"):
            return Self.json(deviceInfo(announce: nil))
        case ("POST", "/api/localsend/v2/register"):
            if let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any] {
                Log.shared.info("LocalSend: register from \(req.peerIP) alias=\(obj["alias"] as? String ?? "?")")
            }
            return Self.json(deviceInfo(announce: nil))
        case ("POST", "/api/localsend/v2/prepare-upload"):
            return prepareUpload(req)
        case ("POST", "/api/localsend/v2/upload"):
            return upload(req)
        case ("POST", "/api/localsend/v2/cancel"):
            return cancel(req)
        default:
            return Self.json(["error": "not found"], status: 404)
        }
    }

    private func prepareUpload(_ req: HTTPRequest) -> HTTPResponse {
        guard let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
              let files = obj["files"] as? [String: Any], !files.isEmpty else {
            return Self.json(["error": "invalid body"], status: 400)
        }
        let info = obj["info"] as? [String: Any] ?? [:]
        let senderAlias = info["alias"] as? String ?? "?"
        // Text message (LocalSend "message"): text/* file(s) with a non-nil `preview` → show it
        // and answer 204 — no upload follows (preview already holds the whole text).
        let parsed = files.values.compactMap { $0 as? [String: Any] }
        if !parsed.isEmpty, parsed.count == files.count,
           parsed.allSatisfy({ f in
               let ft = f["fileType"] as? String ?? ""
               let pv = f["preview"] as? String ?? ""
               return (ft == "text" || ft.hasPrefix("text/")) && !pv.isEmpty
           }) {
            let text = parsed.compactMap { $0["preview"] as? String }.joined(separator: "\n")
            Log.shared.info("LocalSend: message from \(senderAlias) (\(req.peerIP)) chars=\(text.count)")
            DispatchQueue.main.async { self.onMessage?(senderAlias, text) }
            return HTTPResponse(status: 204)
        }
        let sid = Self.randomHex(8)
        var tokens: [String: String] = [:]
        var pending: [String: Pending] = [:]
        for (fid, raw) in files {
            guard let f = raw as? [String: Any] else { continue }
            let tok = Self.randomHex(8)
            tokens[fid] = tok
            pending[fid] = Pending(fileName: f["fileName"] as? String ?? "file",
                                   size: (f["size"] as? NSNumber)?.int64Value ?? 0,
                                   sha256: f["sha256"] as? String,
                                   token: tok)
        }
        guard !pending.isEmpty else {
            return Self.json(["error": "no files"], status: 400)
        }
        sessionsLock.lock()
        sessions[sid] = Session(alias: senderAlias, peer: req.peerIP, files: pending)
        sessionsLock.unlock()
        Log.shared.info("LocalSend: prepare-upload from \(senderAlias) (\(req.peerIP)) files=\(pending.count) [\(pending.values.map { $0.fileName }.joined(separator: ", "))]")
        DispatchQueue.main.async { self.onIncoming?(senderAlias, pending.count) }
        return Self.json(["sessionId": sid, "files": tokens])
    }

    private func upload(_ req: HTTPRequest) -> HTTPResponse {
        let sid = Self.query(req.query, "sessionId")
        let fid = Self.query(req.query, "fileId")
        let token = Self.query(req.query, "token")
        guard !sid.isEmpty, !fid.isEmpty, !token.isEmpty else {
            return Self.json(["error": "missing parameters"], status: 400)
        }
        sessionsLock.lock()
        let ses = sessions[sid]
        sessionsLock.unlock()
        guard let pf = ses?.files[fid], pf.token == token else {
            return Self.json(["error": "invalid token"], status: 403)
        }
        if let expect = pf.sha256?.lowercased(), !expect.isEmpty {
            let actual: String
            if let bf = req.bodyFile {
                actual = Self.sha256Hex(ofFile: bf) ?? ""
            } else {
                actual = SHA256.hash(data: req.body).map { String(format: "%02x", $0) }.joined()
            }
            if actual.lowercased() != expect {
                if let bf = req.bodyFile { try? FileManager.default.removeItem(at: bf) }
                Log.shared.info("LocalSend: checksum mismatch for \(pf.fileName)")
                return Self.json(["error": "checksum mismatch"], status: 422)
            }
        }
        let dest = FileInbox.uniqueURL(for: pf.fileName)
        guard FileInbox.save(body: req.body, bodyFile: req.bodyFile, to: dest) else {
            return Self.json(["error": "save failed"], status: 500)
        }
        Log.shared.info("LocalSend: received \(dest.lastPathComponent) (\(pf.size) B) from \(req.peerIP)")
        var finished: (Int, Int64, String)?
        sessionsLock.lock()
        if var s = sessions[sid] {
            s.done.insert(fid)
            s.bytes += pf.size
            if s.done.count >= s.files.count {
                finished = (s.done.count, s.bytes, s.alias)
                sessions.removeValue(forKey: sid)
            } else {
                sessions[sid] = s
            }
        }
        sessionsLock.unlock()
        if let f = finished {
            Log.shared.info("LocalSend: session complete — \(f.0) files, \(f.1) B from \(f.2) → \(FileInbox.dir.path)")
            DispatchQueue.main.async { self.onFilesReceived?(f.0, f.1, f.2) }
        }
        return HTTPResponse(status: 200)
    }

    private func cancel(_ req: HTTPRequest) -> HTTPResponse {
        let sid = Self.query(req.query, "sessionId")
        sessionsLock.lock()
        sessions.removeValue(forKey: sid)
        sessionsLock.unlock()
        Log.shared.info("LocalSend: session cancelled \(sid.suffix(4))")
        return HTTPResponse(status: 200)
    }

    // MARK: - helpers

    private static func json(_ obj: Any, status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json; charset=utf-8"], body: data)
    }

    private static func query(_ q: String, _ key: String) -> String {
        for part in q.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count >= 1, kv[0] == key {
                let raw = kv.count > 1 ? kv[1] : ""
                return raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
            }
        }
        return ""
    }

    private static func randomHex(_ bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &b)
        return b.map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256Hex(ofFile url: URL) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        var hasher = SHA256()
        while true {
            let d = fh.readData(ofLength: 1_048_576)
            if d.isEmpty { break }
            hasher.update(data: d)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
