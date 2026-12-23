import Foundation

final class Log {
    static let shared = Log()
    /// All log lines go through this serial queue: logging never blocks the main thread, a
    /// request handler or the mpv event thread on stdout/file I/O.
    private let queue = DispatchQueue(label: "MacastNext.log", qos: .utility)
    private let fmt: DateFormatter
    private var fh: FileHandle?
    let logPath: String

    private init() {
        fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss.SSS"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        logPath = dir.appendingPathComponent("MacastNext.log").path
        FileManager.default.createFile(atPath: logPath, contents: nil)
        fh = FileHandle(forWritingAtPath: logPath)
    }

    func info(_ s: String) { write("INFO", s) }
    func error(_ s: String) { write("ERR ", s) }

    private func write(_ level: String, _ s: String) {
        queue.async { [self] in
            let line = "[\(fmt.string(from: Date()))] \(level) \(s)\n"
            guard let d = line.data(using: .utf8) else { return }
            try? FileHandle.standardOutput.write(contentsOf: d)
            try? fh?.write(contentsOf: d)
        }
    }

    /// Wait until every queued line is on disk (call on exit paths).
    func flush() { queue.sync {} }
}
