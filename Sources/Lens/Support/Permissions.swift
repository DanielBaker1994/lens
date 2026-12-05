import AppKit
import ApplicationServices
import CoreGraphics

/// Accessibility (read apps, post ⌘C/⌘V) and Screen Recording (OCR under the mouse). The hotkey needs neither.
@MainActor
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system prompts for whatever is missing and opens the matching Settings pane.
    static func request() {
        if !accessibility {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            open("Privacy_Accessibility")
        } else if !screenRecording {
            _ = CGRequestScreenCaptureAccess()
            open("Privacy_ScreenCapture")
        }
    }

    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
