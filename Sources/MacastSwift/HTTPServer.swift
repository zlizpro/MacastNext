import Foundation
import Darwin

struct HTTPRequest {
    let method: String
    let path: String
    /// Raw query string (after '?'), e.g. "query=log" or "p=1".
    var query: String = ""
    let headers: [String: String]   // lower-cased keys
    let body: Data
    let peerIP: String
    /// True when the request line used the NVA protocol token (e.g. `SETUP / NVA/1.0`).
    var nvaProtocol: Bool = false
}

struct HTTPResponse {
    var status: Int = 200
    var headers: [String: String] = [:]
    var body: Data = Data()
    var isSOAP = false
    /// Overrides the status-line protocol (NVA answers `NVA/1.0 200 OK`).
    var protocolName: String? = nil
    /// Called after the response was written with the raw client socket; the server then
    /// stops touching it (used to hand a SETUP connection over to the NVA binary protocol).
    var handoff: ((Int32) -> Void)? = nil

    init(status: Int = 200, headers: [String: String] = [:], body: Data = Data(), isSOAP: Bool = false) {
        self.status = status
        self.headers = headers
        self.body = body
        self.isSOAP = isSOAP
    }

    init(status: Int = 200, contentType: String, body: String) {
        self.status = status
        self.headers = ["Content-Type": contentType]
        self.body = Data(body.utf8)
    }
}

/// POSIX HTTP/1.1 server: GET / POST / SUBSCRIBE / UNSUBSCRIBE, one request per connection.
final class HTTPServer {
    typealias Handler = (HTTPRequest) -> HTTPResponse

    enum ServerError: Error, CustomStringConvertible {
        case socketFailed(Int32)
        case bindFailed(Int32)
        case listenFailed(Int32)
        var description: String {
            switch self {
            case .socketFailed(let e): return "socket() failed errno=\(e)"
            case .bindFailed(let e): return "bind() failed errno=\(e)"
            case .listenFailed(let e): return "listen() failed errno=\(e)"
            }
        }
    }

    private var listenSock: Int32 = -1
    private(set) var port: UInt16 = 0
    private var running = false
    private let handler: Handler
    private let serverHeader: String

    init(serverHeader: String, handler: @escaping Handler) {
        self.serverHeader = serverHeader
        self.handler = handler
    }

    func start(preferredPort: UInt16 = 0) throws {
        listenSock = socket(AF_INET, SOCK_STREAM, 0)
        guard listenSock >= 0 else { throw ServerError.socketFailed(errno) }
        var yes: Int32 = 1
        setsockopt(listenSock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = preferredPort.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY

        let br = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(listenSock, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard br == 0 else {
            let e = errno
            close(listenSock)
            listenSock = -1
            throw ServerError.bindFailed(e)
        }
        guard listen(listenSock, 32) == 0 else {
            let e = errno
            close(listenSock)
            listenSock = -1
            throw ServerError.listenFailed(e)
        }

        var bound = sockaddr_in()
        var blen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(listenSock, sa, &blen)
            }
        }
        port = UInt16(bigEndian: bound.sin_port)

        running = true
        Thread.detachNewThread { [self] in self.acceptLoop() }
    }

    func stop() {
        running = false
        if listenSock >= 0 {
            close(listenSock)
            listenSock = -1
        }
    }

    private func acceptLoop() {
        while running {
            var from = sockaddr_in()
            var flen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let client = withUnsafeMutablePointer(to: &from) { p -> Int32 in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(listenSock, sa, &flen)
                }
            }
            if client < 0 {
                if running { usleep(100_000) }
                continue
            }
            let peer = String(cString: inet_ntoa(from.sin_addr))
            DispatchQueue.global().async { [self] in serve(client: client, peer: peer) }
        }
    }

    private func serve(client: Int32, peer: String) {
        var handedOff = false
        defer { if !handedOff { close(client) } }
        var tv = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        let headTerm = Data("\r\n\r\n".utf8)
        var headerRange: Range<Data.Index>?
        while data.count < 32768 {
            let n = recv(client, &buf, buf.count, 0)
            if n <= 0 { return }
            data.append(buf, count: n)
            if let r = data.range(of: headTerm) { headerRange = r; break }
        }
        guard let head = headerRange,
              let headText = String(data: data.subdata(in: 0..<head.lowerBound), encoding: .utf8) else { return }

        let lines = headText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return }
        let parts = requestLine.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return }
        let method = parts[0].uppercased()
        let proto = parts.count >= 3 ? parts[2] : ""
        let isNVA = proto.hasPrefix("NVA")
        var rawPath = parts[1]
        var query = ""
        if let q = rawPath.firstIndex(of: "?") {
            query = String(rawPath[rawPath.index(after: q)...])
            rawPath = String(rawPath[..<q])
        }
        let path = rawPath

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let idx = line.firstIndex(of: ":") else { continue }
            let k = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
            headers[k] = v
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let need = min(max(contentLength, 0), 1_048_576)
        var body = data.subdata(in: head.upperBound..<data.count)
        while body.count < need {
            let n = recv(client, &buf, min(buf.count, need - body.count), 0)
            if n <= 0 { break }
            body.append(buf, count: n)
        }

        let req = HTTPRequest(method: method, path: path, query: query, headers: headers, body: body, peerIP: peer, nvaProtocol: isNVA)
        let resp = handler(req)
        writeResponse(resp, to: client)
        Log.shared.info("HTTP \(method) \(path)\(isNVA ? " [NVA]" : "") from \(peer) → \(resp.status)")
        if let handoff = resp.handoff {
            handedOff = true   // socket ownership passes to the NVA connection handler
            handoff(client)
        }
    }

    private func writeResponse(_ resp: HTTPResponse, to client: Int32) {
        let reason: String
        switch resp.status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        case 412: reason = "Precondition Failed"
        case 500: reason = "Internal Server Error"
        default: reason = "Error"
        }
        var headers = resp.headers
        headers["Content-Length"] = String(resp.body.count)
        headers["Connection"] = "close"
        headers["Server"] = serverHeader
        if resp.isSOAP { headers["EXT"] = "" }

        var head = "\(resp.protocolName ?? "HTTP/1.1") \(resp.status) \(reason)\r\n"
        for (k, v) in headers { head += "\(k): \(v)\r\n" }
        head += "\r\n"

        var out = Data(head.utf8)
        out.append(resp.body)
        out.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let n = send(client, base.advanced(by: sent), raw.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}
