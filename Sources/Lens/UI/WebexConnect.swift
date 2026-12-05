import AppKit
import SwiftUI

/// "Connect Webex": paste a Webex token once; it goes into the Keychain (lens-webex) and is checked straight away.
@MainActor
final class WebexConnectWindow {
    static let shared = WebexConnectWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 250), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Lens: Connect Webex"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: WebexConnectView())
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        Log.info("webex", "connect window opened")
    }
}

struct WebexConnectView: View {
    @State private var token = ""
    @State private var status = Webex.connected ? "Connected (token in the Keychain)." : "Not connected."
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lens talks to Webex directly (chats, files, sending), so nothing pops up in the Webex app.")
                .font(.system(size: 13))
            HStack {
                Button("Get my token (opens developer.webex.com)") {
                    NSWorkspace.shared.open(URL(string: "https://developer.webex.com/docs/getting-started")!)
                }
                Spacer()
            }
            SecureField("Paste the Bearer token here", text: $token).textFieldStyle(.roundedBorder)
            HStack {
                Text(status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Save") { save() }.keyboardShortcut(.defaultAction).disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 520)
    }

    private func save() {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Webex.store(token: t) else { status = "Could not save to the Keychain."; return }
        token = ""
        busy = true
        Task {
            defer { busy = false }
            do {
                let rooms = try await Webex(config: Config.load()).rooms()
                status = "Connected: \(rooms.count) chats found."
            } catch {
                status = "Saved, but Webex said: \(error)"
            }
        }
    }
}
