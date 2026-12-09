import AppKit

/// Lens as ssh's SSH_ASKPASS: scp from Lens has no terminal, so ssh asks here (passphrase / PIN in a native dialog,
/// yes-no confirmations, and the "touch your key" notice). ssh runs `Lens <prompt>` with LENS_ASKPASS=1.
/// Usage: `AskPass.environment()` → the variables Runner adds to an ssh/scp command.
@MainActor
enum AskPass {
    static var isAskPass: Bool { ProcessInfo.processInfo.environment["LENS_ASKPASS"] == "1" }

    /// The variables `environment()` sets: a command that must not use the askpass panel (`Lens pam-run`) drops them.
    nonisolated static let variables = ["SSH_ASKPASS", "SSH_ASKPASS_REQUIRE", "LENS_ASKPASS", "DISPLAY"]

    /// SSH_ASKPASS pointing at this binary; `force` so ssh uses it even without a terminal or DISPLAY.
    static func environment() -> [String: String] {
        guard let exe = Bundle.main.executablePath else { return [:] }
        return ["SSH_ASKPASS": exe, "SSH_ASKPASS_REQUIRE": "force", "LENS_ASKPASS": "1", "DISPLAY": ":0"]
    }

    /// Answers one ssh prompt and exits: stdout + exit 0 = answer/yes, exit 1 = cancelled/no.
    /// The panel comes up in front with the keyboard (Lens activates for it), so you can type the passphrase straight
    /// away; it cancels itself after `timeout`.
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
                             styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = "Lens: SSH"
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
        signal(SIGTERM) { _ in exit(1) }   // AppKit ignores SIGTERM; ssh and Lens's cleanup must be able to close the panel
        panel.center()
        // A key panel alone is not enough: while another app is active (the terminal) the keystrokes still go there.
        // Activating this process moves the keyboard here; when it exits macOS returns to the app you were in.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if let field { panel.makeFirstResponder(field) }
        // the line tests wait for before typing: the panel is key and Lens is the active app
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { (NSApp.keyWindow as? KeyPanel)?.tellIfReady() }
        }
        // never wait forever: an unanswered prompt cancels, so ssh exits instead of hanging in the background
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
            Log.error("askpass", "no answer in \(Int(timeout)) s, cancelled")
            exit(1)
        }
        app.run()
        exit(1)
    }

    /// how long a prompt waits for you before it cancels
    static let timeout: TimeInterval = 120

    /// The prompt panel; logs once it is key in the active app (tests type only then).
    final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        private var told = false
        override func becomeKey() {
            super.becomeKey()
            tellIfReady()
        }
        func tellIfReady() {
            guard !told, isKeyWindow, NSApp.isActive else { return }
            told = true
            Log.info("askpass", "panel has the keyboard")
        }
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
        panel.title = "Lens: SSH"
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
