import SwiftUI
import ServiceManagement

@main
struct DarkappleApp: App {
    var body: some Scene { Window("Darkapple", id: "monitor") { ControlView() }.defaultSize(width: 640, height: 480) }
}
struct ControlView: View {
    @State private var serviceStatus = "Checking service registration…"
    @State private var message = ""
    @State private var monitor = LocalMonitor(
        directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Darkapple Local"),
        binaries: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS"))
    @State private var summary = "Local monitoring stopped."
    @State private var running = false
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    private let engine = SMAppService.daemon(plistName: "com.afterdark.darksignal.plist")
    private let service = SMAppService.daemon(plistName: "com.afterdark.darkapple.plist")
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Darkapple").font(.largeTitle)
            Text("Continuous macOS security observations for After Dark.")
            Text("Local polling").font(.headline)
            Text("Runs while this window is open. Reports stay on this Mac.")
            Text(summary).font(.callout).textSelection(.enabled)
            HStack {
                Button(running ? "Stop local monitoring" : "Start local monitoring") {
                    do {
                        if monitor.active { monitor.stop() } else { try monitor.start() }
                        summary = monitor.summary()
                    } catch { summary = error.localizedDescription }
                    running = monitor.active
                }
                Button("Open data folder") { NSWorkspace.shared.open(monitor.directory) }
                    .disabled(!FileManager.default.fileExists(atPath: monitor.directory.path))
            }
            Divider()
            Text("System services").font(.headline)
            Text(serviceStatus)
            HStack {
                Button("Enable monitoring") {
                    guard Bundle.main.bundlePath == "/Applications/Darkapple.app",
                          ["config.json", "darksignal.json"].allSatisfy({
                              FileManager.default.fileExists(atPath: "/Library/Application Support/Darkapple/" + $0)
                          }) else {
                        message = "Install the app and both system configs first, or use local polling."
                        return
                    }
                    do {
                        if engine.status == .notRegistered { try engine.register() }
                        if service.status == .notRegistered { try service.register() }
                        message = "Approve both services in System Settings if requested."
                    }
                    catch { message = error.localizedDescription }
                    refresh()
                }
                Button("Disable monitoring") {
                    service.unregister { error in DispatchQueue.main.async {
                        message = error?.localizedDescription ?? "Darkapple unregistered. Darksignal remains registered for other producers."
                        refresh()
                    } }
                }
                Button("System Settings") { SMAppService.openSystemSettingsLoginItems() }
            }
            Text("Real-time Endpoint Security also requires Full Disk Access and an Apple-approved signed sensor. Polling remains available without it.").font(.caption)
            Text(message).font(.caption).textSelection(.enabled)
        }.padding(24).onAppear { refresh() }
        .onReceive(timer) { _ in
            if running {
                summary = monitor.summary()
                running = monitor.active
            }
            refresh()
        }
        .onDisappear { monitor.stop(); running = false; summary = monitor.summary() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in monitor.stop() }
    }
    private func refresh() {
        if service.status == .enabled && engine.status != .enabled {
            serviceStatus = "Darkapple registered. Darksignal still needs registration or approval."
            return
        }
        switch service.status {
        case .enabled: serviceStatus = "Background service registered. Use darkapple status for collection and delivery health."
        case .requiresApproval: serviceStatus = "Background service needs approval in System Settings."
        case .notRegistered: serviceStatus = "Background service is not registered."
        case .notFound: serviceStatus = "Background service bundle is missing."
        @unknown default: serviceStatus = "Unknown registration status."
        }
    }
}
