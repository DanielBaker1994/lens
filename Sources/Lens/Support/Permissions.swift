import AppKit
import ApplicationServices
import CoreGraphics

/// Accessibility (read apps, post ⌘C/⌘V) and Screen Recording (OCR under the mouse). The hotkey needs neither.
@MainActor
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    /// Requests every missing permission from macOS; opens the exact Settings pane only when `openPane` is true.
    static func request(openPane: Bool = true) {
        let needAX = !accessibility
        let needScreen = !screenRecording
        if needAX {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        if needScreen {
            _ = CGRequestScreenCaptureAccess()
        }
        if openPane {
            if needAX {
                open("Privacy_Accessibility")
            } else if needScreen {
                open("Privacy_ScreenCapture")
            }
        }
        Log.info("permissions", "requested(openPane=\(openPane)): ax=\(accessibility) screen=\(screenRecording)")
    }

    /// Opens the exact pane and brings its window to the front (AeroSpace otherwise leaves it on another workspace).
    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.activate()
            for bin in ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"] where FileManager.default.isExecutableFile(atPath: bin) {
                let list = await Runner.run("\(bin) list-windows --all --format '%{window-id}|%{app-name}'", env: [:], timeout: 5)
                if let id = list.stdout.split(separator: "\n").first(where: { $0.contains("System Settings") })?.split(separator: "|").first {
                    _ = await Runner.run("\(bin) focus --window-id \(id)", env: [:], timeout: 5)
                }
                break
            }
        }
    }
}
