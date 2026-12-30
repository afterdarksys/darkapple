import Foundation
import Darwin

/// Session owned by the foreground application. No API credentials or login items.
final class LocalMonitor {
    let directory: URL
    private let binaries: URL
    private var children: [Process] = []
    private var started = Date.distantPast
    var active: Bool { !children.isEmpty }

    init(directory: URL, binaries: URL) {
        self.directory = directory
        self.binaries = binaries.resolvingSymlinksInPath()
    }

    private func launch(_ name: String, _ config: [String: Any]) throws {
        let url = directory.appendingPathComponent(name + ".json")
        let data = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let process = Process()
        process.executableURL = binaries.appendingPathComponent(name)
        process.arguments = ["run", "--config", url.path]
        try process.run()
        children.append(process)
    }

    func start() throws {
        guard !active else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let attrs = try fm.attributesOfItem(atPath: directory.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid(),
              (attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let socket = directory.appendingPathComponent("ipc/s.sock").path
        guard socket.utf8.count < 104 else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        started = Date()
        do {
            try launch("darksignal", [
                "mode": "host", "host": "local-mac", "socket": socket,
                "state_dir": directory.appendingPathComponent("reports").path,
                "destination": ["type": "local"],
                "producers": ["darkapple": ["exe": binaries.appendingPathComponent("darkappled").path,
                                            "uid": geteuid()] as [String: Any]]
            ])
            try launch("darkappled", [
                "host": "local-mac", "darksignal_socket": socket,
                "state_dir": directory.appendingPathComponent("sensor").path,
                "interval_seconds": 10
            ])
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        for child in children.reversed() where child.isRunning { child.terminate() }
        children.removeAll()
    }

    private func status(_ folder: String) -> [String: Any]? {
        let path = directory.appendingPathComponent(folder + "/status.json")
        guard let data = try? Data(contentsOf: path),
              let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ms = doc["updated_at_ms"] as? Double,
              ms >= started.timeIntervalSince1970 * 1000 - 1,
              abs(Date().timeIntervalSince1970 - ms / 1000) < 45 else { return nil }
        return doc
    }

    func summary() -> String {
        guard active else { return "Local monitoring stopped." }
        if let failed = children.first(where: { !$0.isRunning }) {
            let name = failed.executableURL?.lastPathComponent ?? "Monitor"
            stop()
            return "\(name) exited (\(failed.terminationStatus)). Check the configuration and permissions in the data folder."
        }
        guard let sensor = status("sensor"), let store = sensor["store"] as? [String: Any],
              let records = store["records"] as? Int, let pending = store["pending"] as? Int,
              let refused = store["refused"] as? Int, let engine = status("reports"),
              let accepted = engine["accepted"] as? Int else {
            return Date().timeIntervalSince(started) > 45 ? "Status is stale or missing." : "Waiting for the first collection and analysis…"
        }
        let coverage = sensor["coverage"] as? [String: [String: Any]] ?? [:]
        let sources = coverage.keys.sorted().map { key in
            key + ": " + (coverage[key]?["status"] as? String ?? "unknown")
        }
        return "\(records) records · \(pending) pending · \(refused) refused · \(accepted) accepted this session\n" + sources.joined(separator: " · ")
    }
}
