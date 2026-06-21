import SwiftUI
import AppKit
import ApplicationServices

// MARK: - Server controller

@MainActor
final class ServerController: ObservableObject {
    enum State: Equatable {
        case stopped
        case starting
        case running
        case needsPermission(String)
        case failed(String)
    }

    @Published var state: State = .stopped
    @Published var log: String = ""

    // Config (defaults match the brief).
    @Published var width = 1620   // portrait (e.g. reMarkable Paper Pro)
    @Published var height = 2160
    @Published var port = 5900
    @Published var password = ""   // empty == no VNC authentication

    private var virtualDisplay: VirtualDisplay?
    private var macVNC: Process?

    var isRunning: Bool {
        switch state { case .stopped, .failed: return false; default: return true }
    }

    /// Path to the embedded patched macVNC executable.
    private var macVNCPath: String {
        let res = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        return res.appendingPathComponent("macVNC.app/Contents/MacOS/macVNC").path
    }

    func start() {
        guard !isRunning else { return }
        log = ""
        state = .starting

        // Accessibility uses a non-prompting check, so the app won't appear in the
        // list on its own. Trigger the system prompt so the user can enable
        // "VirtualVNC" (no-op once already trusted). Screen Recording self-registers
        // when macVNC starts capturing.
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary) {
            appendLog("Approve the Accessibility prompt and enable “VirtualVNC”, then click Start again.\n")
        }

        // 1. Create the virtual display off the main thread - its setup polls
        //    (blocks) while the display comes online asynchronously, so running it
        //    on the main thread would freeze the UI and starve the callbacks.
        let w = width, h = height
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let vd = VirtualDisplay()
            var err: NSString?
            let ok = vd.start(withWidth: UInt32(w), height: UInt32(h), error: &err)
            DispatchQueue.main.async {
                guard let self else { return }
                guard ok else {
                    self.state = .failed("Virtual display: \(err ?? "unknown error")")
                    return
                }
                self.virtualDisplay = vd
                self.appendLog("Virtual display created (id \(vd.displayID)), serving \(vd.servedWidth)×\(vd.servedHeight).\n")
                self.launchMacVNC(displayID: vd.displayID)
            }
        }
    }

    // 2. Spawn the patched macVNC bound to that exact display. macVNC runs as a
    //    normal child, so macOS attributes its Accessibility / Screen Recording
    //    checks to this app (the responsible process) - the permissions are
    //    granted to "VirtualVNC", not to macVNC.
    private func launchMacVNC(displayID: UInt32) {
        guard FileManager.default.isExecutableFile(atPath: macVNCPath) else {
            state = .failed("macVNC binary not found in app bundle.")
            virtualDisplay?.stop(); virtualDisplay = nil
            return
        }
        var args = ["-displayid", String(displayID), "-rfbport", String(port)]
        if password.isEmpty {
            appendLog("No password set - serving without authentication.\n")
        } else {
            args += ["-passwd", password]
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: macVNCPath)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in self?.handleOutput(text) }
        }
        proc.terminationHandler = { [weak self] p in
            Task { @MainActor in self?.handleTermination(p.terminationStatus) }
        }
        do {
            try proc.run()
            macVNC = proc
        } catch {
            state = .failed("Failed to launch macVNC: \(error.localizedDescription)")
            virtualDisplay?.stop()
            virtualDisplay = nil
        }
    }

    func stop() {
        macVNC?.terminationHandler = nil
        macVNC?.terminate()
        macVNC = nil
        virtualDisplay?.stop()
        virtualDisplay = nil
        state = .stopped
        appendLog("Stopped.\n")
    }

    private func handleOutput(_ text: String) {
        appendLog(text)
        if text.contains("Listening for VNC") {
            state = .running
        }
        // macVNC exits when it lacks Accessibility (input) or Screen Recording (capture).
        if text.contains("control your computer") || text.contains("Accessibility") {
            state = .needsPermission("Accessibility")
        }
        if text.contains("Screen Recording") || text.contains("screen recording") {
            state = .needsPermission("Screen Recording")
        }
    }

    private func handleTermination(_ status: Int32) {
        virtualDisplay?.stop()
        virtualDisplay = nil
        macVNC = nil
        // If we already flagged a permission need, keep that more useful state.
        if case .needsPermission = state { return }
        if case .running = state {
            state = .failed("macVNC exited (status \(status)).")
        } else if case .starting = state {
            state = .failed("macVNC exited during startup (status \(status)).")
        }
    }

    private func appendLog(_ text: String) {
        log += text
        if log.count > 12000 { log = String(log.suffix(10000)) }
    }
}

// MARK: - System Settings deep links

enum Privacy {
    static func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - UI

struct ContentView: View {
    @StateObject private var server = ServerController()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            GroupBox {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("Resolution")
                        HStack(spacing: 6) {
                            intField($server.width, width: 60); Text("×")
                            intField($server.height, width: 60); Text("px")
                        }
                    }
                    GridRow {
                        Text("Port"); intField($server.port, width: 70)
                    }
                    GridRow {
                        Text("Password")
                        TextField("", text: $server.password)
                            .textFieldStyle(.roundedBorder).frame(width: 160)
                    }
                }
                .disabled(server.isRunning)
                .padding(6)
            }

            controls
            permissionHints
            logView
        }
        .padding(18)
        .frame(minWidth: 460, minHeight: 520)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Virtual Display VNC").font(.title2).bold()
            Text("Off-screen display served over VNC - your real screen is untouched.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if server.isRunning {
                Button(role: .destructive) { server.stop() } label: {
                    Label("Stop", systemImage: "stop.fill").frame(width: 90)
                }.keyboardShortcut(".")
            } else {
                Button { server.start() } label: {
                    Label("Start", systemImage: "play.fill").frame(width: 90)
                }.keyboardShortcut(.return).buttonStyle(.borderedProminent)
            }
            statusBadge
            Spacer()
        }
    }

    @ViewBuilder private var statusBadge: some View {
        switch server.state {
        case .stopped:
            badge("Stopped", .gray)
        case .starting:
            badge("Starting…", .orange)
        case .running:
            badge("Running - vnc://localhost:\(server.port)", .green)
        case .needsPermission(let what):
            badge("Grant \(what) permission, then Start again", .orange)
        case .failed(let msg):
            badge(msg, .red)
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var permissionHints: some View {
        HStack(spacing: 10) {
            Text("First run needs:").font(.caption).foregroundStyle(.secondary)
            Button("Screen Recording") { Privacy.open("Privacy_ScreenCapture") }
                .buttonStyle(.link).font(.caption)
            Button("Accessibility") { Privacy.open("Privacy_Accessibility") }
                .buttonStyle(.link).font(.caption)
            Text("→ enable “VirtualVNC”").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var logView: some View {
        GroupBox("Log") {
            ScrollView {
                Text(server.log.isEmpty ? "-" : server.log)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }
            .frame(maxWidth: .infinity, minHeight: 130)
        }
    }

    private func intField(_ value: Binding<Int>, width: CGFloat) -> some View {
        TextField("", value: value, format: .number.grouping(.never))
            .textFieldStyle(.roundedBorder).frame(width: width)
    }
}

@main
struct VirtualVNCApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentSize)
    }
}
