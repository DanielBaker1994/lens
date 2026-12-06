import AppKit
import CoreGraphics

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

    /// Webex: open the chat, verify via Accessibility that Webex is frontmost with its compose field focused,
    /// and only then paste file URLs (restoring the previous clipboard). Never posts Enter; if verification fails,
    /// leaves the file URLs on the clipboard so the user can paste manually.
    static func attach(_ paths: [String], inChat room: String) async -> AttachResult {
        guard !Task.isCancelled else { return .clipboardOnly(reason: "Cancelled") }
        let pb = NSPasteboard.general
        let saved = save(pb)
        pb.clearContents()
        // File URLs only (never plain-text paths, which would paste raw "/Users/..." text if Webex prefers strings)
        pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        Webex.open(room: room)

        guard AXIsProcessTrusted() else {
            Log.error("textio", "webex-attach skipped ⌘V: Accessibility not granted; files left on clipboard")
            return .clipboardOnly(reason: "Accessibility is off")
        }

        // Wait up to 2.5 s for Webex to come to front with an editable message box (AXTextArea) focused
        var verifiedPID: pid_t?
        var enabledWebAX = false
        var lastReason = "Webex did not come to the front"
        for attempt in 0..<10 {
            do { try await Task.sleep(for: .milliseconds(250)) } catch {
                restore(saved, pb)
                Log.info("textio", "webex-attach cancelled while waiting for Webex; clipboard restored")
                return .clipboardOnly(reason: "Cancelled")
            }
            if attempt == 2, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "Cisco-Systems.Spark").first {
                app.activate()
            }
            guard let front = NSWorkspace.shared.frontmostApplication,
                  front.bundleIdentifier == "Cisco-Systems.Spark" else {
                lastReason = "Webex is not in front"
                continue
            }
            if !enabledWebAX {
                _ = AX.enableWeb(AX.app(front.processIdentifier), bundleID: "Cisco-Systems.Spark")
                enabledWebAX = true
            }
            let state = ContextCapture.focusedState(pid: front.processIdentifier)
            if state.editable && state.role == "AXTextArea" {
                verifiedPID = front.processIdentifier
                Log.info("textio", "webex-attach verified compose focus (role=\(state.role ?? "?")) after \((attempt + 1) * 250)ms")
                break
            }
            lastReason = "Webex message box is not focused (role=\(state.role ?? "none"))"
        }

        guard !Task.isCancelled else {
            restore(saved, pb)
            Log.info("textio", "webex-attach cancelled before ⌘V; clipboard restored")
            return .clipboardOnly(reason: "Cancelled")
        }
        guard let pid = verifiedPID, verifyFrontmost(pid, action: "webex-attach-cmd-v") else {
            Log.error("textio", "webex-attach aborted ⌘V (\(lastReason)); \(paths.count) file(s) left on clipboard")
            return .clipboardOnly(reason: lastReason)
        }
        key(9, .maskCommand)   // ⌘V: attaches; no Enter is ever sent
        await uncancellableSleep(500)
        restore(saved, pb)
        Log.info("textio", "webex-attach pasted \(paths.count) file(s) into Webex (not sent) and restored clipboard")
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
