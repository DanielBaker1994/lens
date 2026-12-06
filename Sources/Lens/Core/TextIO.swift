import AppKit
import CoreGraphics
import LensCore

/// Gets text out of, and puts text back into, the app in front: ⌘A/⌘C/⌘V with the clipboard restored afterwards.
/// Posting keys needs Accessibility. Usage: `let t = await TextIO.copy(selectAll: true); await TextIO.paste(t, selectAll: true)`
@MainActor
enum TextIO {
    typealias Saved = [[NSPasteboard.PasteboardType: Data]]

    /// Verify the expected process is frontmost right before posting synthetic keystrokes.
    static func verifyFrontmost(_ expectedPID: pid_t?, action: String) -> Bool {
        guard let expectedPID, expectedPID > 0 else { return true }
        let front = NSWorkspace.shared.frontmostApplication
        let actualPID = front?.processIdentifier ?? 0
        guard actualPID == expectedPID else {
            Log.error("textio", "\(action) aborted: frontmost app is \(front?.bundleIdentifier ?? "none") (pid \(actualPID)), expected pid \(expectedPID)")
            return false
        }
        Log.info("textio", "\(action) verified frontmost pid \(actualPID) (\(front?.bundleIdentifier ?? "?"))")
        return true
    }

    /// ⌘C (after ⌘A when selectAll) and wait up to 0.6 s for the clipboard to change; the old clipboard is put back.
    static func copy(selectAll: Bool, expectedPID: pid_t? = nil) async -> String? {
        guard !Task.isCancelled, verifyFrontmost(expectedPID, action: selectAll ? "copy-all" : "copy") else { return nil }
        let pb = NSPasteboard.general
        let saved = save(pb)
        let before = pb.changeCount
        if selectAll {
            key(0, .maskCommand)   // a
            do { try await Task.sleep(for: .milliseconds(60)) } catch { restore(saved, pb); return nil }
            guard !Task.isCancelled, verifyFrontmost(expectedPID, action: "copy-after-select-all") else {
                restore(saved, pb)
                return nil
            }
        }
        guard !Task.isCancelled else { restore(saved, pb); return nil }
        key(8, .maskCommand)       // c
        var text: String?
        for _ in 0..<30 {
            do { try await Task.sleep(for: .milliseconds(20)) } catch { restore(saved, pb); return nil }
            if pb.changeCount != before { text = pb.string(forType: .string); break }
        }
        if text == nil {
            Log.error("textio", "copy timed out after 600ms (selectAll=\(selectAll))")
        }
        restore(saved, pb)
        return text
    }

    /// Replace the selection (or, with selectAll, the whole field) with `text` via ⌘V; the old clipboard is put back.
    /// Returns false if the expected target app was no longer frontmost or the task was cancelled before posting ⌘V.
    @discardableResult
    static func paste(_ text: String, selectAll: Bool, html: String? = nil, expectedPID: pid_t? = nil) async -> Bool {
        guard !Task.isCancelled, verifyFrontmost(expectedPID, action: "paste") else { return false }
        let pb = NSPasteboard.general
        let saved = save(pb)
        pb.clearContents()
        if let html { pb.setString(html, forType: .html) }   // Outlook / browsers take the rich version
        pb.setString(text, forType: .string)
        if selectAll {
            key(0, .maskCommand)
            do { try await Task.sleep(for: .milliseconds(60)) } catch { restore(saved, pb); return false }
            guard !Task.isCancelled, verifyFrontmost(expectedPID, action: "paste-after-select-all") else {
                restore(saved, pb)
                return false
            }
        }
        do { try await Task.sleep(for: .milliseconds(40)) } catch { restore(saved, pb); return false }
        guard !Task.isCancelled, verifyFrontmost(expectedPID, action: "paste-cmd-v") else {
            restore(saved, pb)
            return false
        }
        key(9, .maskCommand)       // v
        await uncancellableSleep(500)
        restore(saved, pb)
        return true
    }

    /// Types `text` over the selection as key events (no clipboard); "" deletes the selection. False if focus moved.
    static func type(_ text: String, expectedPID: pid_t) async -> Bool {
        guard !Task.isCancelled, verifyFrontmost(expectedPID, action: "type") else { return false }
        guard let src = CGEventSource(stateID: .privateState) else { return false }
        if text.isEmpty { key(51, []); try? await Task.sleep(for: .milliseconds(30)); return true }   // delete
        let units = Array(text.utf16)
        var i = 0
        while i < units.count {   // macOS takes up to 20 UTF-16 units per key event
            var chunk = Array(units[i..<min(i + 20, units.count)])
            if (0xD800...0xDBFF).contains(chunk.last ?? 0), i + chunk.count < units.count { chunk.removeLast() }   // keep surrogate pairs together
            guard let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) else { return false }
            down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            i += chunk.count
            try? await Task.sleep(for: .milliseconds(12))
        }
        try? await Task.sleep(for: .milliseconds(40))
        return true
    }

    /// ⌘C in Finder (or any app that copies files) → the file paths; the old clipboard is put back.
    static func copyFiles(expectedPID: pid_t? = nil) async -> [String] {
        guard !Task.isCancelled, verifyFrontmost(expectedPID, action: "copy-files") else { return [] }
        let pb = NSPasteboard.general
        let saved = save(pb)
        let before = pb.changeCount
        key(8, .maskCommand)
        var paths: [String] = []
        for _ in 0..<30 {
            do { try await Task.sleep(for: .milliseconds(20)) } catch { restore(saved, pb); return [] }
            if pb.changeCount != before {
                let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
                paths = urls.map(\.path)
                break
            }
        }
        if paths.isEmpty {
            Log.error("textio", "copyFiles timed out after 600ms")
        }
        restore(saved, pb)
        return paths
    }

    enum AttachResult: Sendable {
        case pasted
        case clipboardOnly(reason: String)
    }

    private enum PastePayload {
        case files([String])
        case text(String)

        func write(to pb: NSPasteboard) {
            pb.clearContents()
            switch self {
            case .files(let paths):
                // File URLs only (never plain-text paths, which would paste raw "/Users/..." text if the app prefers strings)
                pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
            case .text(let s):
                pb.setString(s, forType: .string)
            }
        }

        var summary: String {
            switch self {
            case .files(let paths): "\(paths.count) file(s)"
            case .text(let s): "\(s.count) chars"
            }
        }
    }

    /// Webex: open the chat, verify the compose box via Accessibility, paste file URLs (never sends).
    static func attach(_ paths: [String], inChat room: String) async -> AttachResult {
        await pasteInWebex(payload: .files(paths), room: room, logPrefix: "webex-attach")
    }

    /// Webex, the chat that is open: back to Webex, verify its message box via Accessibility, paste the files (never sends).
    static func attachHere(_ paths: [String], webexPID: pid_t) async -> AttachResult {
        await pasteIntoVerifiedCompose(
            payload: .files(paths), targetBundleID: "Cisco-Systems.Spark", appLabel: "Webex", logPrefix: "webex-attach-here",
            attempts: { 10 },
            activate: { NSRunningApplication(processIdentifier: webexPID)?.activate() },
            verifyFocus: { pid in
                let state = ContextCapture.focusedState(pid: pid)
                if state.editable && state.role == "AXTextArea" { return (true, "") }
                return (false, "Webex message box is not focused (role=\(state.role ?? "none"))")
            }
        )
    }

    /// Webex: open the chat, verify the compose box via Accessibility, paste text (e.g. fenced code; never sends).
    static func pasteText(_ text: String, inChat room: String) async -> AttachResult {
        await pasteInWebex(payload: .text(text), room: room, logPrefix: "webex-code")
    }

    /// Outlook Web in Chrome: focus/open the compose tab, verify the compose body via Accessibility, paste file URLs (never sends).
    static func attachToOutlookWeb(_ paths: [String], composeURL: String, customURL: String?) async -> AttachResult {
        var tabResult: Chrome.OutlookTabResult = .front
        return await pasteIntoVerifiedCompose(
            payload: .files(paths),
            targetBundleID: "com.google.Chrome",
            appLabel: "Chrome",
            logPrefix: "outlook-web-attach",
            attempts: {
                switch tabResult {
                case .front, .switched: 10
                case .opened: 16
                case .failed: 0
                }
            },
            activate: { tabResult = await Chrome.focusOutlookWebTab(composeURL: composeURL, customURL: customURL) },
            verifyFocus: { pid in
                guard let url = ContextCapture.focusedWebURL(pid: pid), OutlookWeb.matchesURL(url, customURL: customURL) else {
                    return (false, "Active Chrome tab is not Outlook Web")
                }
                let state = ContextCapture.focusedState(pid: pid)
                if state.editable && state.role == "AXTextArea" { return (true, "") }
                return (false, "Outlook Web compose body is not focused (role=\(state.role ?? "none"))")
            }
        )
    }

    private static func pasteInWebex(payload: PastePayload, room: String, logPrefix: String) async -> AttachResult {
        await pasteIntoVerifiedCompose(
            payload: payload,
            targetBundleID: "Cisco-Systems.Spark",
            appLabel: "Webex",
            logPrefix: logPrefix,
            attempts: { 10 },
            activate: { Webex.open(room: room) },
            verifyFocus: { pid in
                let state = ContextCapture.focusedState(pid: pid)
                if state.editable && state.role == "AXTextArea" { return (true, "") }
                return (false, "Webex message box is not focused (role=\(state.role ?? "none"))")
            }
        )
    }

    /// Shared attach/paste flow: put `payload` on pasteboard, activate target app, verify compose focus via AX, ⌘V and restore.
    private static func pasteIntoVerifiedCompose(
        payload: PastePayload,
        targetBundleID: String,
        appLabel: String,
        logPrefix: String,
        attempts: () -> Int,
        activate: () async -> Void,
        verifyFocus: (pid_t) -> (ok: Bool, reason: String)
    ) async -> AttachResult {
        guard !Task.isCancelled else { return .clipboardOnly(reason: "Cancelled") }
        let pb = NSPasteboard.general
        let saved = save(pb)
        payload.write(to: pb)
        await activate()

        guard !Task.isCancelled else {
            restore(saved, pb)
            Log.info("textio", "\(logPrefix) cancelled during activation; clipboard restored")
            return .clipboardOnly(reason: "Cancelled")
        }
        guard AXIsProcessTrusted() else {
            Log.error("textio", "\(logPrefix) skipped ⌘V: Accessibility not granted; \(payload.summary) left on clipboard")
            return .clipboardOnly(reason: "Accessibility is off")
        }

        let maxAttempts = attempts()
        var verifiedPID: pid_t?
        var enabledWebAX = false
        var lastReason = maxAttempts == 0 ? "Could not open \(appLabel)" : "\(appLabel) did not come to the front"
        for attempt in 0..<maxAttempts {
            do { try await Task.sleep(for: .milliseconds(250)) } catch {
                restore(saved, pb)
                Log.info("textio", "\(logPrefix) cancelled while waiting for \(appLabel); clipboard restored")
                return .clipboardOnly(reason: "Cancelled")
            }
            if attempt == 2, let app = NSRunningApplication.runningApplications(withBundleIdentifier: targetBundleID).first {
                app.activate()
            }
            guard let front = NSWorkspace.shared.frontmostApplication,
                  front.bundleIdentifier == targetBundleID else {
                lastReason = "\(appLabel) is not in front"
                continue
            }
            if !enabledWebAX {
                _ = AX.enableWeb(AX.app(front.processIdentifier), bundleID: targetBundleID)
                enabledWebAX = true
            }
            let check = verifyFocus(front.processIdentifier)
            if check.ok {
                verifiedPID = front.processIdentifier
                Log.info("textio", "\(logPrefix) verified compose focus after \((attempt + 1) * 250)ms")
                break
            }
            lastReason = check.reason
        }

        guard !Task.isCancelled else {
            restore(saved, pb)
            Log.info("textio", "\(logPrefix) cancelled before ⌘V; clipboard restored")
            return .clipboardOnly(reason: "Cancelled")
        }
        guard let pid = verifiedPID, verifyFrontmost(pid, action: "\(logPrefix)-cmd-v") else {
            Log.error("textio", "\(logPrefix) aborted ⌘V (\(lastReason)); \(payload.summary) left on clipboard")
            return .clipboardOnly(reason: lastReason)
        }
        key(9, .maskCommand)   // ⌘V: attaches/pastes; no Enter is ever sent
        await uncancellableSleep(500)
        restore(saved, pb)
        Log.info("textio", "\(logPrefix) pasted \(payload.summary) into \(appLabel) (not sent) and restored clipboard")
        return .pasted
    }

    /// Post-⌘V delay that ignores caller task cancellation so the target app reads the pasteboard before restore.
    private static func uncancellableSleep(_ ms: Int) async {
        await Task { try? await Task.sleep(for: .milliseconds(ms)) }.value
    }

    static func setClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Places file URLs on the general pasteboard so the user can press ⌘V in a draft.
    static func setFilesClipboard(_ paths: [String]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
    }

    private static func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        guard let src = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func save(_ pb: NSPasteboard) -> Saved {
        (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
    }

    private static func restore(_ saved: Saved, _ pb: NSPasteboard) {
        pb.clearContents()
        guard !saved.isEmpty else { return }
        pb.writeObjects(saved.map { entry in
            let item = NSPasteboardItem()
            for (t, data) in entry { item.setData(data, forType: t) }
            return item
        })
    }
}
