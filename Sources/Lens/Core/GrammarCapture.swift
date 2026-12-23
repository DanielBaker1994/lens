import AppKit
import LensCore

/// Reads the text Grammar fast… polishes from the app in front: the selection, else the message body. Accessibility only, nothing is typed,
/// pasted or selected in that app. Only when Accessibility gives nothing, `readByCopy` falls back to ⌘A ⌘C (a read; the old clipboard comes
/// back); that is the one keystroke grammar can still post, and it never changes the app's text: after ⌘A ⌘C a → collapses the selection so the next key
/// the user types does not replace the draft; the clipboard is restored on every exit (`TextIO.copy`).
@MainActor
enum GrammarCapture {
    /// Your own message only: in a mail the quoted thread and the signature stay out (the thread goes as context, `ThreadCapture`).
    static func ownText(_ text: String, ctx: AppContext, wholeField: Bool) -> String {
        guard DefaultActions.isEmailContext(bundleID: ctx.bundleID, url: ctx.url) else { return text }
        let parts = EmailSplit.split(text, windowTitle: wholeField ? ctx.windowTitle : nil)
        return parts.mine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : parts.mine
    }

    /// The selection (explicit: whatever you selected), else the message body when the focus is in it, by Accessibility. Never a search box,
    /// To, Subject, the reading pane or a stale snapshot: those are the clipboard, waiting for ⌘⏎ (`GrammarFast.isDraftBody`).
    static func read(_ ctx: AppContext) -> String? {
        if let sel = ctx.selection, !sel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ownText(sel, ctx: ctx, wholeField: false)
        }
        guard let v = ContextCapture.focusedDraftBody(pid: ctx.pid).value, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return ownText(v, ctx: ctx, wholeField: true)
    }

    /// The fallback when Accessibility returned nothing: copy the selection (or everything when nothing is selected).
    static func readByCopy(_ ctx: AppContext, withTargetFocused: ((@MainActor () async -> Void) async -> Void)) async -> String? {
        var got: String?
        await withTargetFocused {
            got = await TextIO.copy(selectAll: (ctx.selection ?? "").isEmpty, collapseAfter: true, expectedPID: ctx.pid)
        }
        guard let t = got, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        Log.info("grammar", "Accessibility could not read the text: used a ⌘C copy (\(t.count) chars)")
        return ownText(t, ctx: ctx, wholeField: (ctx.selection ?? "").isEmpty)
    }
}
