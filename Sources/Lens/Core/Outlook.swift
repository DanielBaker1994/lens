import AppKit
import Foundation
import LensCore

/// Attaches local files to an Outlook email: Outlook desktop via AppleScript when running, else Outlook Web in Chrome via verified ⌘V. Never sends.
@MainActor
enum Outlook {
    static func attach(_ paths: [String], config: Config) async -> Executor.Outcome {
        let resolved = paths.map { ($0 as NSString).standardizingPath }
        guard !resolved.isEmpty else { return .failed("Nothing to attach.") }
        let missing = resolved.filter { !FileManager.default.fileExists(atPath: $0) }
        guard missing.isEmpty else { return .failed("Not found: \(missing.joined(separator: ", "))") }

        let desktopRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Outlook").isEmpty
        if desktopRunning {
            return await attachDesktop(resolved)
        }
        return await attachWeb(resolved, config: config)
    }

    /// Attaches files to Outlook desktop's frontmost draft (or a new draft) via AppleScript; never sends.
    private static func attachDesktop(_ paths: [String]) async -> Executor.Outcome {
        let quotedArgs = paths.map(Template.quote).joined(separator: " ")
        let cmd = "osascript -e \(Template.quote(OutlookAppleScript.attachSource)) -- \(quotedArgs)"
        Log.info("outlook", "desktop attach \(paths.count) file(s) via AppleScript")
        let r = await Runner.run(cmd, env: [:], timeout: 15)
        if r.cancelled || Task.isCancelled { return .done(nil) }
        guard r.status == 0 else {
            let err = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            Log.error("outlook", "desktop AppleScript failed (exit \(r.status)): \(AppContext.short(err, 400))")
            TextIO.setFilesClipboard(paths)
            let detail = err.isEmpty ? "" : "\n\n\(err)"
            return .failed("Outlook desktop didn't accept AppleScript (New Outlook or Automation denied). Files are on the clipboard — click your draft and press ⌘V.\(detail)")
        }
        let mode = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = mode == "draft" ? "your Outlook draft" : "a new Outlook draft"
        Log.info("outlook", "attached \(paths.count) file(s) to \(target) (not sent)")
        let count = paths.count == 1 ? "1 file" : "\(paths.count) files"
        return .done("Attached \(count) to \(target): review and send when ready.")
    }

    /// Focuses/opens Outlook Web in Chrome, verifies compose body via Accessibility, pastes file URLs (else leaves on clipboard).
    private static func attachWeb(_ paths: [String], config: Config) async -> Executor.Outcome {
        let customURL = config.settings["outlook_url"]?.string
        let composeURL = OutlookWeb.composeURL(customURL: customURL, bookmarkURLs: [])   // reading Chrome's files trips macOS's app-data block
        let res = await TextIO.attachToOutlookWeb(paths, composeURL: composeURL, customURL: customURL)
        if Task.isCancelled { return .done(nil) }
        switch res {
        case .pasted:
            let count = paths.count == 1 ? "1 file" : "\(paths.count) files"
            Log.info("outlook", "attached \(paths.count) file(s) in Outlook Web (not sent)")
            return .done("Attached \(count) in Outlook Web: review and send when ready.")
        case .clipboardOnly(let reason):
            Log.info("outlook", "left \(paths.count) file(s) on clipboard for Outlook Web (\(reason))")
            return .done("Files are on the clipboard (\(reason)). Click the message body in Outlook Web and press ⌘V.")
        }
    }
}
