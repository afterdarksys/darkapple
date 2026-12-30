import Foundation

@main
struct Smoke {
    static func main() throws {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: "/private/tmp/da-local-\(UUID().uuidString)")
        let binaries = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("build/Darkapple.app/Contents/MacOS")
        let session = LocalMonitor(directory: dir, binaries: binaries)
        try session.start()
        defer {
            session.stop()
            Thread.sleep(forTimeInterval: 2)
            try? fm.removeItem(at: dir)
        }
        for _ in 0..<45 {
            Thread.sleep(forTimeInterval: 1)
            let text = session.summary()
            guard session.active else { throw NSError(domain: text, code: 1) }
            if text.contains("records ·") && text.contains("0 refused") {
                let data = try Data(contentsOf: dir.appendingPathComponent("reports/status.json"))
                let doc = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let producers = doc?["producers"] as? [String: [String: Any]]
                if doc?["destination"] as? String == "local",
                   let last = producers?["darkapple"]?["last_health_ms"] as? Double, last > 0 {
                    print("PASS: authenticated local health and collection\n" + text)
                    return
                }
            }
        }
        throw NSError(domain: session.summary(), code: 2)
    }
}
