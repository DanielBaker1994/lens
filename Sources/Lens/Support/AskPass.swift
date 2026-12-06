import AppKit

/// Lens as ssh's SSH_ASKPASS: scp from Lens has no terminal, so ssh asks here (passphrase / PIN in a native dialog,
/// yes-no confirmations, and the "touch your key" notice). ssh runs `Lens <prompt>` with LENS_ASKPASS=1.
/// Usage: `AskPass.environment()` → the variables Runner adds to an ssh/scp command.
@MainActor
enum AskPass {
    static var isAskPass: Bool { ProcessInfo.processInfo.environment["LENS_ASKPASS"] == "1" }

    /// SSH_ASKPASS pointing at this binary; `force` so ssh uses it even without a terminal or DISPLAY.
    static func environment() -> [String: String] {
        guard let exe = Bundle.main.executablePath else { return [:] }
        return ["SSH_ASKPASS": exe, "SSH_ASKPASS_REQUIRE": "force", "LENS_ASKPASS": "1", "DISPLAY": ":0"]
    }

    /// Answers one ssh prompt and exits: stdout + exit 0 = answer/yes, exit 1 = cancelled/no.
    /// A non-activating panel: it takes the keyboard without Lens having to become the active app (macOS won't let a
    /// background process steal focus), so you can type the passphrase straight away.
    static func run(prompt rawPrompt: String) -> Never {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = ProcessInfo.processInfo.environment["SSH_ASKPASS_PROMPT"] ?? ""
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        Log.info("askpass", "\(mode.isEmpty ? "ask" : mode): \(prompt.prefix(120))")
        if mode == "none" { notice(prompt) }   // "Confirm user presence …": stays up until ssh kills it
        let confirm = mode == "confirm"
        let secret = prompt.range(of: #"passphrase|password|PIN"#, options: [.regularExpression, .caseInsensitive]) != nil
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: confirm ? 120 : 150),
                             styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = "Lens · ssh"
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = false
        let v = panel.contentView!
        let label = NSTextField(wrappingLabelWithString: prompt.isEmpty ? "ssh needs your key" : prompt)
        label.frame = NSRect(x: 20, y: confirm ? 52 : 82, width: 380, height: 40)
        v.addSubview(label)
        var field: NSTextField?
        if !confirm {
            let f = secret ? NSSecureTextField(frame: NSRect(x: 20, y: 50, width: 380, height: 24)) : NSTextField(frame: NSRect(x: 20, y: 50, width: 380, height: 24))
            v.addSubview(f)
            field = f
        }
        let ok = NSButton(title: confirm ? "Yes" : "OK", target: Answer.shared, action: #selector(Answer.ok))
        ok.frame = NSRect(x: 310, y: 12, width: 90, height: 28)
        ok.bezelStyle = .push
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: confirm ? "No" : "Cancel", target: Answer.shared, action: #selector(Answer.cancel))
        cancel.frame = NSRect(x: 214, y: 12, width: 90, height: 28)
        cancel.bezelStyle = .push
        cancel.keyEquivalent = "\u{1b}"
        v.addSubview(ok)
        v.addSubview(cancel)
        Answer.shared.field = field
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        if let field { panel.makeFirstResponder(field) }
        app.run()
        exit(1)
    }

    /// A panel that takes the keyboard while another app stays active.
    final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    /// The panel's buttons: print the answer and exit.
    @MainActor final class Answer: NSObject {
        static let shared = Answer()
        var field: NSTextField?
        @objc func ok() {
            if let field { print(field.stringValue) }
            fflush(stdout)
            exit(0)
        }
        @objc func cancel() {
            Log.info("askpass", "cancelled")
            exit(1)
        }
    }

    private static func notice(_ text: String) -> Never {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 70), styleMask: [.titled, .nonactivatingPanel, .hudWindow, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.title = "Lens · ssh"
        panel.level = .floating
        let label = NSTextField(wrappingLabelWithString: text.isEmpty ? "Touch your security key" : text)
        label.frame = NSRect(x: 16, y: 12, width: 328, height: 46)
        panel.contentView?.addSubview(label)
        panel.center()
        panel.orderFrontRegardless()
        signal(SIGTERM) { _ in exit(0) }
        NSApplication.shared.run()
        exit(0)
    }
}
