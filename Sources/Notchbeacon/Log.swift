import Foundation

/// Schreibt eine Zeile ins Protokoll `~/Library/Logs/Notchbeacon.log`.
/// Menschen hängen dieses Protokoll an öffentliche Fehlermeldungen: keine Termin-, Projekt-, Datei- oder Kontonamen, keine Befehle.
/// Der Selbsttest spielt Zustände nur vor; seine Zeilen läsen sich im echten Protokoll wie wirklich geschehen.
func log(_ s: String) { if !LogFile.quiet { LogFile.shared.write("\(Date()) \(s)\n") } }

final class LogFile: @unchecked Sendable {
    static let shared = LogFile(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Notchbeacon.log"))

    static let quiet = CommandLine.arguments.contains("--selftest")

    private let url: URL
    private let limit: Int
    init(_ url: URL, limit: Int = 1_000_000) { self.url = url; self.limit = limit }

    private let queue = DispatchQueue(label: "notchbeacon.log")

    /// Hängt an. Wird die Datei zu groß, heißt sie ab da `….1`, und eine neue beginnt.
    func write(_ line: String) {
        let data = Data(line.utf8)
        queue.sync {
            let fm = FileManager.default
            let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
            if size > 0, size + data.count > limit {
                let old = url.appendingPathExtension("1")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) { _ = fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            guard let h = try? FileHandle(forWritingTo: url) else { return }
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        }
    }

    static func selfTest() -> [String] {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("notchbeacon-log-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch { return ["Protokoll: Testordner – \(error)"] }
        let url = dir.appendingPathComponent("Notchbeacon.log"), old = dir.appendingPathComponent("Notchbeacon.log.1")
        func text(_ u: URL) -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "" }

        var bad: [String] = []
        // Das echte Protokoll bleibt vom Selbsttest unberührt.
        let mark = "Selbsttest \(UUID().uuidString)"
        Notchbeacon.log(mark)
        if text(shared.url).contains(mark) { bad.append("Protokoll: Der Selbsttest schreibt ins echte Protokoll") }
        let log = LogFile(url, limit: 1000)
        log.write("erste\n"); log.write("zweite\n")
        if text(url) != "erste\nzweite\n" { bad.append("Protokoll: Zeilen fehlen") }
        let rights = ((try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        if rights != 0o600 { bad.append("Protokoll: Rechte \(String(rights, radix: 8)) statt 600") }
        // Aus mehreren Threads zugleich: keine Zeile geht verloren, das Protokoll wächst nicht über die Grenze.
        DispatchQueue.concurrentPerform(iterations: 100) { log.write("Zeile \($0)\n") }
        let both = text(old) + text(url)
        if (0..<100).contains(where: { !both.contains("Zeile \($0)\n") }) { bad.append("Protokoll: Zeilen gehen verloren") }
        DispatchQueue.concurrentPerform(iterations: 500) { log.write("Zeile \($0)\n") }
        if text(url).utf8.count > 1000 || text(old).utf8.count > 1000 { bad.append("Protokoll: wächst über die Grenze") }
        if text(old).isEmpty { bad.append("Protokoll: der ältere Teil fehlt") }
        return bad
    }
}
