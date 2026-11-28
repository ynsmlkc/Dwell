import Foundation

/// Reads Dwell's local state without touching ad accounting.
///
/// Only `health` and `peek` are sent: both are read-only and never count an impression.
/// `tick` would count one, so it is never sent.
struct DaemonState: Equatable {
    var reachable = false
    var phase = "idle"          // idle | showing | cooldown
    var paused = false
    var authenticated = false
    var viewsToday = 0
    /// The line the status line is showing right now (`brand — text`), nil when there is none.
    var adLine: String?
    /// False when the daemon is too old to answer `peek`: the notch then has no real line to show.
    var peekSupported = false
}

enum Daemon {
    static var home: String {
        ProcessInfo.processInfo.environment["DWELL_HOME"] ?? (NSHomeDirectory() + "/.dwell")
    }

    static func read() -> DaemonState {
        var s = DaemonState()
        s.viewsToday = viewsToday()
        guard let reply = request(#"{"t":"health"}"#),
              let obj = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
              let info = obj["info"] as? [String: Any] else { return s }
        s.reachable = true
        s.phase = info["phase"] as? String ?? "idle"
        s.paused = info["paused"] as? Bool ?? false
        s.authenticated = info["authenticated"] as? Bool ?? false

        // `peek` is read-only: it shows what the status line counts, and counts nothing itself.
        if let reply = request(#"{"t":"peek"}"#),
           let obj = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
           obj["t"] as? String == "peek" {
            s.peekSupported = true
            if let ad = obj["ad"] as? [String: Any], let line = ad["line"] as? String, !line.isEmpty {
                s.adLine = line
            }
        }
        return s
    }

    /// One newline-delimited JSON request over the daemon's Unix socket, 300 ms budget.
    static func request(_ line: String) -> Data? {
        let path = ProcessInfo.processInfo.environment["DWELL_SOCKET"] ?? (home + "/dwelld.sock")
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var tv = timeval(tv_sec: 0, tv_usec: 300_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in bytes.enumerated() { buf[i] = b }
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard ok == 0 else { return nil }

        let msg = Array((line + "\n").utf8)
        guard write(fd, msg, msg.count) == msg.count else { return nil }

        var out = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            out.append(contentsOf: chunk[0..<n])
            if let nl = out.firstIndex(of: 0x0A) { return out.prefix(upTo: nl) }
        }
        return nil
    }

    /// Impressions logged since local midnight (the daemon appends one JSON line per impression).
    static func viewsToday() -> Int {
        guard let text = try? String(contentsOfFile: home + "/impressions.jsonl", encoding: .utf8) else { return 0 }
        let midnight = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 * 1000
        var n = 0
        for line in text.split(separator: "\n").suffix(2000) {
            guard let r = line.range(of: "\"clientTs\":") else { continue }
            let digits = line[r.upperBound...].prefix { $0.isNumber }
            if let ts = Double(digits), ts >= midnight { n += 1 }
        }
        return n
    }
}
