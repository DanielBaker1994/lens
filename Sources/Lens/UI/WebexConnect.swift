import AppKit
import SwiftUI

/// "Connect Webex": paste a Webex token once; it goes into the Keychain (lens-webex) and is checked straight away.
@MainActor
final class WebexConnectWindow {
    static let shared = WebexConnectWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 270), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Lens: Connect Webex"
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.contentView = NSHostingView(rootView: WebexConnectView())
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        Log.info("webex", "connect window opened")
    }
}

struct WebexConnectView: View {
    @State private var token = ""
    @State private var isConnected = Webex.connected
    @State private var status = WebexConnectView.initialStatus()
    @State private var busy = false

    private static func initialStatus() -> String {
        if Webex.tokenInvalidated { return "Token expired or rejected (401). Paste a fresh token." }
        return Webex.connected ? "Connected (token in the Keychain)." : "Not connected."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lens uses the Webex API to list chats and download files without Webex pop-ups. Attachments are pasted into your message box; Lens never sends.")
                .font(.system(size: 13))
            Text("Personal Webex tokens expire after 12 hours. If a request returns 401, Lens shows \"Connect Webex\" again.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Get my token (opens developer.webex.com)") {
                    NSWorkspace.shared.open(URL(string: "https://developer.webex.com/docs/getting-started")!)
                }
                Spacer()
                if isConnected || Webex.storedToken() != nil {
                    Button("Disconnect", role: .destructive) { disconnect() }
                }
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
        .frame(width: 540)
    }

    private func disconnect() {
        if Webex.disconnect() {
            isConnected = false
            status = "Disconnected (token removed from Keychain)."
        } else {
            status = "Could not remove token from the Keychain."
        }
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
                isConnected = true
                status = "Connected: \(rooms.count) chats found."
            } catch {
                isConnected = Webex.connected
                status = "Saved, but Webex said: \(error)"
            }
        }
    }
}
