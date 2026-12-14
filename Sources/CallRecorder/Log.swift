import Foundation

/// The app's own log, ~/Library/Logs/CallRecorder/app.log (Settings → Open log).
///
/// One line per event: local time with its UTC offset (as update.log and pipeline.log write theirs),
/// then `ERROR` or `WARN` for something that went wrong, then `[<call folder>]` for a line about one
/// call, then the message. So `grep ERROR app.log` lists the problems and `grep '\[2026-12-14_1602'`
/// one call's story. What a call said, its summary and a meeting's passcode never go in (see redact).
enum Log {
    /// Past this size app.log is moved to app.log.1 when the app starts (the one before is deleted).
    static let keepBytes = 5_000_000

    static let url: URL = {
        // CALLREC_LOG_DIR: tests write their log lines somewhere else than the real log.
        let dir = ProcessInfo.processInfo.environment["CALLREC_LOG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/CallRecorder")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent("app.log")
        Log.rotate(u)
        // launchd's own files (install.sh's LaunchAgent): only a crash or a framework's warning goes
        // there now, but they were never cut. launchd writes them in append mode, so emptying one
        // the app is writing to is safe (moving it would not be: the app would go on writing to it).
        for name in ["stderr.log", "stdout.log"] { Log.empty(dir.appendingPathComponent(name)) }
        return u
    }()

    /// Empties `log` once it is past `limit` bytes (a file another process holds open for appending).
    static func empty(_ log: URL, limit: Int = Log.keepBytes) {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: log.path))?[.size] as? Int, size > limit,
              let h = try? FileHandle(forWritingTo: log) else { return }
        try? h.truncate(atOffset: 0); try? h.close()
    }

    /// Moves `log` to `<log>.1` once it is past `limit` bytes, replacing the older one: at most two.
    static func rotate(_ log: URL, limit: Int = Log.keepBytes) {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: log.path))?[.size] as? Int, size > limit else { return }
        let old = log.appendingPathExtension("1")
        try? fm.removeItem(at: old)
        try? fm.moveItem(at: log, to: old)
    }
    static let q = DispatchQueue(label: "log")
    private static var said = Set<String>()
    private static let saidLock = NSLock()
    /// Log a message once per run (load() runs every time the menu opens). Any thread.
    static func once(_ s: String) {
        saidLock.lock(); let new = said.insert(s).inserted; saidLock.unlock()
        if new { write(s) }
    }
    /// Something went wrong that the owner or a bug report needs: `grep ERROR app.log`.
    static func error(_ s: String) { write("ERROR " + s) }
    /// Something unusual that the app got past (a retry, a fallback).
    static func warn(_ s: String) { write("WARN " + s) }
    /// A line about one call, tagged with its folder's name.
    static func call(_ dir: URL, _ s: String) { write("[\(dir.lastPathComponent)] " + s) }
    static func callError(_ dir: URL, _ s: String) { error("[\(dir.lastPathComponent)] " + s) }

    /// Local time with its offset ("2026-12-14T17:19:24.395+02:00"): the same clock as update.log and
    /// pipeline.log, and the milliseconds order lines written in one second. Thread-safe.
    private static let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = .autoupdatingCurrent   // a trip moves the offset without a restart
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// The lines also go to stderr only in a terminal (a run by hand): under launchd stderr is
    /// stderr.log, and every line was written there twice.
    private static let echo = isatty(STDERR_FILENO) != 0

    static func write(_ s: String) {
        let line = "\(stamp.string(from: Date())) \(redact(s))\n"
        let data = Data(line.utf8)
        q.async {
            // The throwing writes: the old ones raise an exception that ends the app (a full disk).
            if echo { try? FileHandle.standardError.write(contentsOf: data) }
            if let h = try? FileHandle(forWritingTo: url) {
                _ = try? h.seekToEnd(); try? h.write(contentsOf: data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }

    /// A meeting address's passcode or token never reaches the log (Zoom's ?pwd=, Teams' ?p=…,
    /// Whereby's ?roomKey=, Webex's ?MTID=, Jitsi's #jwt=; after `?`, `&` or `#`):
    /// its value is replaced with "…". Punctuation right after it (", then") stays. `p=` only on a
    /// Zoom, Webex or Teams address: elsewhere (a Notion page's ?p=) it names a page, not a secret.
    /// An email address keeps only its domain ("…@acme.com"): enough to tell whose calendar or which
    /// company, not who.
    static func redact(_ s: String) -> String {
        s.replacingOccurrences(of: #"(?<![\w.%+-])[\w.%+-]+(?:@|%40)(?=[\w-]+(?:\.[\w-]+)*\.\p{L}{2,})"#,
                               with: "…@", options: .regularExpression)
            .replacingOccurrences(of: #"([?&#](?:pwd|passcode|password|pass|tk|token|key|roomKey|MTID|jwt)=)"# + redactValue, with: "$1…",
                               options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"(//(?:[\w-]+\.)*(?:zoom\.us|zoomgov\.com|webex\.com|teams\.microsoft\.com|teams\.live\.com)(?::\d+)?[/?#][^\s'"]*?[?&]p=)"#
                                  + redactValue, with: "$1…", options: [.regularExpression, .caseInsensitive])
    }

    /// A value up to the next delimiter, without the punctuation that ends a sentence around it.
    private static let redactValue = #"[^&#\s'"]+?(?=[.,;:!?)\]]*(?:[&#\s'"]|$))"#
}
