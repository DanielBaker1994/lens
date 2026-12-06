import AppKit
import LensCore
import SwiftUI

/// SSH servers you add in Lens: written as a normal ssh config file, `~/external/lens/ssh_config`, which
/// ~/.ssh/config Includes (setup.sh install adds the line), so `ssh NAME` / `scp NAME:…` work everywhere.
/// Usage: `Servers.all()` → every host name Lens offers (yours + ~/.ssh/config's).
struct Server: Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var hostName = ""
    var user = ""
    var port = ""
    var identity = ""
}

@MainActor
enum Servers {
    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("external/lens/ssh_config")
    static let sshConfig = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
    static let includeLine = "Include ~/external/lens/ssh_config"

    static func load() -> [Server] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var out: [Server] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.hasPrefix("#") else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count == 2 else { continue }
            let v = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            switch parts[0].lowercased() {
            case "host": out.append(Server(name: v))
            case "hostname" where !out.isEmpty: out[out.count - 1].hostName = v
            case "user" where !out.isEmpty: out[out.count - 1].user = v
            case "port" where !out.isEmpty: out[out.count - 1].port = v
            case "identityfile" where !out.isEmpty: out[out.count - 1].identity = v
            default: break
            }
        }
        return out
    }

    static func save(_ servers: [Server]) {
        var text = "# ~/external/lens/ssh_config: servers added in Lens (Servers window). Rewritten by Lens; ~/.ssh/config Includes it.\n"
        for s in servers {
            let name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let hostName = s.hostName.trimmingCharacters(in: .whitespacesAndNewlines)
            let user = s.user.trimmingCharacters(in: .whitespacesAndNewlines)
            let port = s.port.trimmingCharacters(in: .whitespacesAndNewlines)
            let identity = s.identity.trimmingCharacters(in: .whitespacesAndNewlines)
            text += "\nHost \(name)\n"
            if !hostName.isEmpty { text += "  HostName \(hostName)\n" }
            if !user.isEmpty { text += "  User \(user)\n" }
            if !port.isEmpty { text += "  Port \(port)\n" }
            if !identity.isEmpty { text += "  IdentityFile \(identity)\n" }
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: file, atomically: true, encoding: .utf8)
        Log.info("servers", "saved \(servers.count) to \(file.path): \(servers.map(\.name).joined(separator: ", "))")
    }

    static var includeInstalled: Bool {
        ((try? String(contentsOf: sshConfig, encoding: .utf8)) ?? "").contains(includeLine)
    }

    /// Adds the Include line the way every machine step is done: the app's own `setup.sh install` (idempotent).
    /// Usage: `await Servers.installInclude()`
    static func installInclude() async -> Bool {
        guard let hook = Bundle.main.url(forResource: "setup", withExtension: "sh") else {
            Log.error("servers", "no setup.sh in the app bundle")
            return false
        }
        let r = await Runner.run("'\(hook.path)' install", env: [:], timeout: 30)
        Log.info("servers", "setup.sh install → exit \(r.status): \(r.stdout.suffix(400))\(r.stderr.suffix(400))")
        return includeInstalled
    }

    /// Your Lens servers first, then ~/.ssh/config's hosts (with its Includes), no duplicates.
    static func all() -> [String] {
        let mine = load().map(\.name)
        let cfg = (try? String(contentsOf: sshConfig, encoding: .utf8)) ?? ""
        let others = SSHHosts.list(configText: cfg, read: { try? String(contentsOfFile: $0, encoding: .utf8) })
        var seen = Set<String>()
        return (mine + others).filter { $0 != "github.com" && seen.insert($0).inserted }
    }
}

/// True while one of Lens's own windows (Servers, Connect Webex) is open: closing the popup must not steal focus from it.
@MainActor
enum ServersWindowOpen {
    static var any: Bool { NSApp.windows.contains { $0.isVisible && !($0 is NSPanel) && $0.styleMask.contains(.titled) } }
}

/// The Servers window: add, edit, remove; Save writes ~/external/lens/ssh_config.
@MainActor
final class ServersWindow {
    static let shared = ServersWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Lens: Servers"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: ServersView())
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        Log.info("servers", "window opened")
    }
}

struct ServersView: View {
    @State private var servers = Servers.load()
    @State private var saved = true
    @State private var includeInstalled = Servers.includeInstalled
    private let others = Servers.all().filter { name in !Servers.load().contains { $0.name == name } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your servers").font(.headline)
            Text("Saved to ~/external/lens/ssh_config, which ~/.ssh/config includes: `ssh NAME` and `scp NAME:…` work in any terminal.")
                .font(.caption).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    ForEach(["Name", "Host or IP", "User", "Port", "Key file", ""], id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
                ForEach($servers) { $s in
                    GridRow {
                        TextField("pve", text: $s.name).frame(width: 120)
                        TextField("10.0.0.2", text: $s.hostName).frame(width: 170)
                        TextField("root", text: $s.user).frame(width: 90)
                        TextField("22", text: $s.port).frame(width: 50)
                        TextField("~/.ssh/id_ed25519", text: $s.identity).frame(width: 170)
                        Button(role: .destructive) { servers.removeAll { $0.id == s.id }; saved = false } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .onChange(of: servers) { saved = false }
            HStack {
                Button { servers.append(Server()); saved = false } label: { Label("Add server", systemImage: "plus") }
                Spacer()
                if !saved { Text("Not saved").font(.caption).foregroundStyle(.orange) }
                Button("Save") { Servers.save(servers); saved = true }.keyboardShortcut("s").buttonStyle(.borderedProminent)
            }
            if !includeInstalled {
                HStack(spacing: 8) {
                    Text("~/.ssh/config does not include Lens's servers file yet.")
                        .font(.caption).foregroundStyle(.orange)
                    Button("Add Include line") { Task { includeInstalled = await Servers.installInclude() } }
                        .controlSize(.small)
                }
            }
            Divider()
            Text("Also offered (from ~/.ssh/config, edit there)").font(.headline)
            ScrollView {
                Text(others.joined(separator: "   ")).font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(minWidth: 740, minHeight: 420)
    }
}
