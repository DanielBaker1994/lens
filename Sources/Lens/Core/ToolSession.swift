import AppKit
import ApplicationServices
import Foundation
import LensCore

/// State and engine of one Tools-tab step: Create File, Format Text (Pretty Print · Table · To Grep · To SQL), Find Window.
/// Pure rules are in `LensCore/PasteTools.swift` and `TextTable.swift`; this file runs processes and reads windows.
/// Usage: `let s = ToolSession(.formatText, text: clipboard, saveDir: "~/Downloads/Lens", mode: .table)`; the palette shows it (`PasteToolsView`), `LensApp+Tools` handles keys.
@MainActor
@Observable
final class ToolSession {
    enum Field { case name, box }
    enum Phase: Equatable { case input, countdown(Int), list, confirm(Int32), killing }

    let tool: PasteTool
    var text = "" { didSet { if tool == .formatText, mode == .prettyPrint, oldValue != text { scheduleFormat() } } }
    /// Format Text: the mode shown (Tab / ⌘1–⌘4 / a click change it; the text stays) and the two chips of To Grep / To SQL
    var mode: FormatTextMode = .prettyPrint {
        didSet { if mode != oldValue { status = nil; preview.saveBar = nil; if mode == .prettyPrint { scheduleFormat() } } }
    }
    var grepWrap = true
    var sqlIN = true
    var sqlQuote: SQLQuoteMode = .quoted
    var tsInterval: TimestampInterval = .m10
    var tsDayInterval: TimestampDayInterval = .d1
    var tsStyle: TimestampStyle = .between
    /// the settings tables (`[prettyprint]`, `[text-table]`), read when the tool opened
    @ObservationIgnored var settings: [String: [String: TOMLValue]] = [:]
    var name = ""
    var field: Field = .box
    /// a line under the box: what the last key did, or what went wrong
    var status: String?
    var statusIsError = false
    /// Pretty Print: the formatted text (nil = not JSON / XML or not yet) and the tool's complaint
    var formatted: String?
    var formatError: String?
    var phase: Phase = .input
    var candidates: [FindWindow.Candidate] = []
    var selected = 0
    let saveDir: String
    /// where this mode saves (`[prettyprint]` / `[text-table]` `save-dir`)
    var modeSaveDir: String { tool == .formatText ? mode.saveDir(settings) : saveDir }
    /// Format Text: the preview's Find and Save-bar state (⌘F, ⌘S; `FormatPreviewWindow.swift`)
    let preview = FormatPreviewState()
    /// the Expand chip (set by `LensApp.openTool`)
    @ObservationIgnored var onExpand: (() -> Void)?
    @ObservationIgnored private var formatTask: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?

    init(_ tool: PasteTool, text: String = "", saveDir: String, mode: FormatTextMode = .prettyPrint, settings: [String: [String: TOMLValue]] = [:]) {
        self.tool = tool
        self.mode = mode
        self.settings = settings
        self.text = text
        self.saveDir = saveDir
        if tool == .formatText, mode == .prettyPrint { scheduleFormat() }
        if tool == .findWindow { phase = .countdown(FindWindow.countdownSeconds) }
    }

    deinit { formatTask?.cancel(); countdownTask?.cancel() }

    func stop() { formatTask?.cancel(); countdownTask?.cancel() }

    var footer: String {
        if tool == .formatText { return preview.saveBar != nil ? FormatTextMode.saveFooter : preview.findOpen ? FormatTextMode.findFooter : mode.footer }
        guard tool == .findWindow else { return tool.footer }
        switch phase {
        case .countdown: return "Esc Back"
        case .list: return candidates.isEmpty ? "Esc Back" : "↑↓ Select   ⏎ Quit…   ⌘R Again   Esc Back"
        case .confirm: return "⏎ Quit app   Esc Back"
        default: return "Esc Back"
        }
    }

    /// What the preview shows now (only the current mode's result is computed)
    var snapshot: FormatSnapshot {
        FormatSnapshot(mode: mode, rawText: text, formatted: formatted, error: formatError,
                       grepOut: mode == .toGrep ? grep.output : "", sqlOut: mode == .toSQL ? sql.output : "",
                       tsOut: mode == .timestamp ? timestamp.output : "",
                       table: mode == .table ? table : TextTable.Table.empty, saveDir: modeSaveDir)
    }

    // MARK: Text to Table

    var table: TextTable.Table { TextTable.parse(text) }

    // MARK: To Grep / To SQL / Timestamp

    var grep: (output: String, count: Int, dupesRemoved: Int) { FormatText.toGrep(text, wrapCommand: grepWrap) }
    var sql: (output: String, count: Int, dupesRemoved: Int, quoted: Bool) { FormatText.toSQL(text, quoteMode: sqlQuote, includeIN: sqlIN) }
    var timestamp: (output: String, parsed: String?, precision: TimestampPrecision?) {
        FormatText.timestampSQL(text, interval: tsInterval, dayInterval: tsDayInterval, style: tsStyle)
    }

    /// The text ⌘⏎ / ⌘S / ⌘⇧C of the current mode copy (Table has its own HTML + Markdown)
    var output: String {
        switch mode {
        case .prettyPrint: prettyOutput
        case .table: TextTable.markdown(table)
        case .toGrep: grep.output
        case .toSQL: sql.output
        case .timestamp: timestamp.output
        }
    }

    // MARK: Pretty Print

    func scheduleFormat() {
        formatTask?.cancel()
        let raw = text
        formatTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let r = await Task.detached { PrettyFormatter.format(raw) }.value
            guard !Task.isCancelled, let self, self.text == raw else { return }
            self.formatted = r.text
            self.formatError = r.error
        }
    }

    /// what ⌘⏎ / ⌘S / ⌘⇧C use: the formatted text, else what is in the box
    var prettyOutput: String { formatted ?? text }

    // MARK: Find Window

    func startCountdown(front: (pid: Int32, name: String)?, then done: @escaping @MainActor () -> Void = {}) {
        countdownTask?.cancel()
        phase = .countdown(FindWindow.countdownSeconds)
        candidates = []
        selected = 0
        countdownTask = Task { [weak self] in
            var left = FindWindow.countdownSeconds
            while left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, case .countdown = self.phase else { return }
                left -= 1
                if left > 0 { self.phase = .countdown(left) }
            }
            guard !Task.isCancelled, let self else { return }
            let liveFront: (pid: Int32, name: String)? = {
                if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
                   let name = app.localizedName { return (app.processIdentifier, name) }
                return front
            }()
            self.candidates = WindowSnapshot.candidates(front: liveFront)
            self.phase = .list
            done()
        }
    }
}

/// `jq` / `xmllint`, as Bansho's Pretty Print does (JSON in-process only when `jq` is missing).
enum PrettyFormatter {
    struct Result: Sendable { var text: String?; var error: String? }

    static func find(_ names: [String], in dirs: [String] = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]) -> String? {
        for d in dirs { for n in names where FileManager.default.isExecutableFile(atPath: d + "/" + n) { return d + "/" + n } }
        return nil
    }

    static func format(_ raw: String) -> Result {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch PrettyPrint.kind(of: t) {
        case .text: return Result()
        case .json:
            if let jq = find(["jq"]) {
                let r = run(jq, ["."], input: t)
                if r.code == 0 { return Result(text: r.out) }
                return Result(error: firstLine(r.err))
            }
            if let out = PrettyPrint.foundationJSON(t) { return Result(text: out) }
            return Result(error: "Not valid JSON")
        case .xml:
            guard let lint = find(["xmllint"]) else { return Result(error: "xmllint is not installed") }
            let r = run(lint, ["--format", "-"], input: t)
            if !r.err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return Result(error: firstLine(r.err)) }
            return r.out.isEmpty ? Result() : Result(text: r.out)
        }
    }

    static func firstLine(_ s: String) -> String { s.split(separator: "\n").first.map(String.init) ?? "Could not format" }

    static func run(_ exe: String, _ args: [String], input: String) -> (out: String, err: String, code: Int32) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let i = Pipe(), o = Pipe(), e = Pipe()
        p.standardInput = i; p.standardOutput = o; p.standardError = e
        do { try p.run() } catch { return ("", error.localizedDescription, 127) }
        DispatchQueue.global().async { i.fileHandleForWriting.write(Data(input.utf8)); try? i.fileHandleForWriting.close() }
        var errData = Data()
        let g = DispatchGroup()
        g.enter()
        DispatchQueue.global().async { errData = e.fileHandleForReading.readDataToEndOfFile(); g.leave() }
        let out = o.fileHandleForReading.readDataToEndOfFile()
        g.wait()
        p.waitUntilExit()
        return (String(decoding: out, as: UTF8.self), String(decoding: errData, as: UTF8.self), p.terminationStatus)
    }
}

/// Bansho's `winwatch --pids2` inside Lens: what is on screen, and what is under the pointer.
enum WindowSnapshot {
    static func candidates(front: (pid: Int32, name: String)?) -> [FindWindow.Candidate] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows: [FindWindow.RawWindow] = list.map { w in
            let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
            return FindWindow.RawWindow(
                pid: Int32(w[kCGWindowOwnerPID as String] as? Int ?? -1), owner: w[kCGWindowOwnerName as String] as? String ?? "?",
                title: w[kCGWindowName as String] as? String ?? "", layer: w[kCGWindowLayer as String] as? Int ?? 0,
                alpha: w[kCGWindowAlpha as String] as? Double ?? 1,
                x: (b["X"] as? Double) ?? 0, y: (b["Y"] as? Double) ?? 0, width: (b["Width"] as? Double) ?? 0, height: (b["Height"] as? Double) ?? 0)
        }
        let mouse = CGEvent(source: nil)?.location ?? .zero
        var focused: (pid: Int32, name: String)?
        var appRef: CFTypeRef?
        if AXIsProcessTrusted(), AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &appRef) == .success, let app = appRef {
            var pid: pid_t = -1
            AXUIElementGetPid(app as! AXUIElement, &pid)
            if pid > 0 { focused = (pid, NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)") }
        }
        let found = FindWindow.candidates(windows: windows, mouse: (mouse.x, mouse.y), focused: focused, front: front, exclude: getpid()) { pid in
            guard let app = NSRunningApplication(processIdentifier: pid) else { return ["not an app"] }
            var n: [String] = []
            if app.activationPolicy == .accessory { n.append("agent") }
            if app.activationPolicy == .prohibited { n.append("background") }
            if app.isHidden { n.append("app hidden") }
            return n
        }
        Log.info("findwindow", "\(found.count) candidates: " + found.map { "\($0.kind) \($0.app) \($0.pid)" }.joined(separator: ", "))
        return found
    }

    /// Quits the whole process: SIGTERM, then SIGKILL after 1.5 s if the process is still there. Returns false when the pid is refused or gone.
    static func kill(_ pid: Int32) async -> Bool {
        if let why = FindWindow.refusal(pid: pid, own: getpid()) { Log.error("findwindow", "kill \(pid) refused: \(why)"); return false }
        guard Darwin.kill(pid, SIGTERM) == 0 else { return false }
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(100))
            if Darwin.kill(pid, 0) != 0 { return true }
        }
        Log.info("findwindow", "pid \(pid) ignored SIGTERM: SIGKILL")
        _ = Darwin.kill(pid, SIGKILL)
        return true
    }
}
