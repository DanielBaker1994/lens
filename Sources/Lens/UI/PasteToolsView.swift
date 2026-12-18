import LensCore
import SwiftUI

/// The Tools-tab steps that are not a list: Create File (name + paste box), Format Text (one fixed-size panel with a mode strip:
/// Pretty Print · Table · To Grep · To SQL), Find Window (countdown, then the candidate list). Shown by `PaletteView` in `.tool`.
/// Keys are `LensApp.handleTool`; the pure rules are `PasteTools.swift` / `TextTable.swift`.
struct PasteToolsView: View {
    let session: ToolSession
    @FocusState private var focus: ToolSession.Field?

    static let rowHeight: CGFloat = 36

    /// content size (the palette adds its header and footer)
    static func size(for session: ToolSession) -> CGSize {
        let w = CGFloat(PasteTool.boxWidth) + 40
        let box = CGFloat(PasteTool.boxLines) * 20 + 16
        switch session.tool {
        case .createFile: return CGSize(width: w, height: 40 + box + 56)
        case .formatText: return CGSize(width: CGFloat(PasteTool.formatWidth), height: CGFloat(PasteTool.formatHeight))   // the same in all four modes: Tab never resizes
        case .findWindow:
            let n = max(1, min(session.candidates.count, 8))
            return CGSize(width: 600, height: session.phase == .list ? CGFloat(n) * rowHeight + 70 : 190)
        }
    }

    var body: some View {
        Group {
            switch session.tool {
            case .createFile: createFile
            case .formatText: formatText
            case .findWindow: findWindow
            }
        }
        .onAppear { focus = session.field }
        .task {   // the panel is not key yet on the first frame: ask again once it is
            for ms in [60, 200, 500] {
                try? await Task.sleep(for: .milliseconds(ms))
                if focus != session.field { focus = session.field }
            }
        }
        .onChange(of: session.field) { _, f in focus = f }
        .onChange(of: session.mode) { _, _ in if !session.preview.barOpen { refocusAfterModeSwitch() } }
        .onChange(of: session.preview.barOpen) { _, open in if !open { session.field = .box; refocusAfterModeSwitch() } }
        .onChange(of: focus) { _, f in if let f, session.field != f { session.field = f } }
    }

    /// A mode switch builds a new TextEditor; `focus` already says `.box`, so SwiftUI never focuses it and typing is dropped
    /// (audit 2026-12-13). Clear, then ask again once the new box exists.
    private func refocusAfterModeSwitch() {
        focus = nil
        Task { @MainActor in
            for ms in [30, 120, 300] {
                try? await Task.sleep(for: .milliseconds(ms))
                if focus != session.field { focus = session.field }
            }
        }
    }

    // MARK: pieces

    private func box(height: CGFloat? = nil, width: CGFloat? = nil, placeholder: String) -> some View {
        @Bindable var s = session
        return TextEditor(text: $s.text)
            .font(.system(size: 13, design: .monospaced))
            .scrollContentBackground(.hidden)
            .focused($focus, equals: .box)
            .padding(8)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topLeading) {
                if session.text.isEmpty { Text(placeholder).foregroundStyle(.tertiary).font(.system(size: 13)).padding(.top, 8).padding(.leading, 13).allowsHitTesting(false) }
            }
    }

    @ViewBuilder private var statusLine: some View {
        if let s = session.status {
            Label(s, systemImage: session.statusIsError ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.system(size: 12)).foregroundStyle(session.statusIsError ? .orange : .secondary).lineLimit(1)
        }
    }

    // MARK: Create File

    private var createFile: some View {
        @Bindable var s = session
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Name").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                TextField(FileFast.defaultName(), text: $s.name)
                    .textFieldStyle(.plain).font(.system(size: 14))
                    .focused($focus, equals: .name)
                    .padding(.horizontal, 8).frame(height: 28)
                    .background(Color.primary.opacity(session.field == .name ? 0.10 : 0.06), in: RoundedRectangle(cornerRadius: 6))
            }
            box(height: CGFloat(PasteTool.boxLines) * 20 + 16, placeholder: "Paste or type the file's contents")
            HStack {
                Text("Saves to \(FileFast.datedDir(root: session.saveDir))").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                statusLine
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Format Text

    static let areaHeight: CGFloat = 368

    private var formatText: some View {
        VStack(alignment: .leading, spacing: 8) {
            modeStrip
            Group {
                switch session.mode {
                case .prettyPrint:
                    HStack(alignment: .top, spacing: 10) {
                        box(height: Self.areaHeight, placeholder: "Paste JSON or XML")
                        result(height: Self.areaHeight)
                    }
                case .table:
                    VStack(spacing: 8) {
                        box(height: 118, placeholder: "Paste text: tabs, | pipes, commas, dashes, columns of spaces…")
                        result(height: Self.areaHeight - 126)
                    }
                case .toGrep:
                    HStack(alignment: .top, spacing: 10) {
                        box(height: Self.areaHeight, placeholder: "Paste words, ids or file names: spaces or lines")
                        result(height: Self.areaHeight)
                    }
                case .toSQL:
                    HStack(alignment: .top, spacing: 10) {
                        box(height: Self.areaHeight, placeholder: "Paste ids or values: lines, spaces or commas")
                        result(height: Self.areaHeight)
                    }
                case .timestamp:
                    HStack(alignment: .top, spacing: 10) {
                        box(height: Self.areaHeight, placeholder: "Paste a timestamp (2026-12-17 15:48:25.123) or date (2026-12-17)")
                        result(height: Self.areaHeight)
                    }
                }
            }
            .frame(height: Self.areaHeight)
            if let bar = session.preview.saveBar {
                FormatSaveBar(state: session.preview, bar: bar).frame(height: 44 + 4, alignment: .top)
            } else {
                HStack(spacing: 6) {
                    chips
                    Spacer()
                    statusLine
                }
                .frame(height: 24)
                Text(infoLine).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(height: 16, alignment: .leading)
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// the rendered result with Find highlights and the Expand chip (`FormatPreviewWindow.swift`)
    private func result(height: CGFloat) -> some View {
        FormatResultView(snapshot: session.snapshot, state: session.preview, onExpand: session.onExpand)
            .frame(maxWidth: .infinity).frame(height: height)
    }

    /// `Pretty Print · Table · To Grep · To SQL`: the palette's tab strip in a dark card; the active mode takes the accent
    private var modeStrip: some View {
        HStack(spacing: 2) {
            ForEach(FormatTextMode.allCases, id: \.self) { m in
                let on = m == session.mode
                Button {
                    session.mode = m
                    session.field = .box
                    focus = .box
                } label: {
                    Text(m.title).font(.system(size: 12, weight: on ? .semibold : .medium))
                    .foregroundStyle(on ? AnyShapeStyle(LensInk.background) : AnyShapeStyle(LensInk.dim))
                    .padding(.horizontal, 11).padding(.vertical, 4)
                    .background(on ? LensInk.accent : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()
                .help("\(m.title) (Tab switches mode)")
                .accessibilityLabel("\(m.title) mode")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
        }
        .padding(3)
        .background(LensInk.header, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
    }

    private func chip(_ label: String, key: String, help: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            session.field = .box
            focus = .box
        } label: {
            HStack(spacing: 5) {
                Text(key).font(.system(size: 10)).opacity(0.6)
                Text(label).font(.system(size: 11, weight: .medium, design: .monospaced))
            }
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(LensInk.accent.opacity(0.18), in: Capsule())
            .overlay(Capsule().stroke(LensInk.accent.opacity(0.5), lineWidth: 0.75))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder private var chips: some View {
        switch session.mode {
        case .toGrep:
            chip(session.grepWrap ? "grep -E '…'" : "Pattern only", key: "⌘G", help: "Toggle grep -E wrapper / pattern only") { session.grepWrap.toggle() }
        case .toSQL:
            chip(session.sqlIN ? "IN (…)" : "(…)", key: "⌘I", help: "Toggle IN (…) / (…)") { session.sqlIN.toggle() }
            chip("Quotes: \(session.sqlQuote.title)", key: "⌘'", help: "Cycle quotes: Auto / Quoted / Unquoted") { session.sqlQuote = session.sqlQuote.next }
        case .timestamp:
            let isDateOnly = session.timestamp.precision == .dateOnly
            chip(session.tsStyle.title, key: "⌘I", help: "Toggle BETWEEN ± INTERVAL / single TO_TIMESTAMP") { session.tsStyle = session.tsStyle.next }
            if session.tsStyle == .between {
                if isDateOnly {
                    chip(session.tsDayInterval.title, key: "⌘M", help: "Cycle window: ±1 / ±2 / ±7 / ±30 days") { session.tsDayInterval = session.tsDayInterval.next }
                } else {
                    chip(session.tsInterval.title, key: "⌘M", help: "Cycle window: ±5 / ±10 / ±15 / ±30 / ±60 min") { session.tsInterval = session.tsInterval.next }
                }
            }
        default: EmptyView()
        }
    }

    private var infoLine: String {
        func counts(_ n: Int, _ dupes: Int) -> String { "\(n) item\(n == 1 ? "" : "s")" + (dupes > 0 ? " · \(dupes) duplicate\(dupes == 1 ? "" : "s") removed" : "") }
        switch session.mode {
        case .prettyPrint:
            return PrettyPrint.kind(of: session.text) == .text ? "JSON via jq · XML via xmllint" : "\(PrettyPrint.ext(session.text).uppercased()) · saves to \(session.modeSaveDir)"
        case .table:
            let t = session.table
            return t.isEmpty ? "No table yet" : "\(t.columns) columns · \(t.rows.count) rows · split on \(t.delimiterLabel)\(t.warnings.isEmpty ? "" : " · " + t.warnings.joined(separator: ", "))"
        case .toGrep:
            let g = session.grep
            return g.count == 0 ? "Words are joined with | for grep -E · saves to \(session.modeSaveDir)" : counts(g.count, g.dupesRemoved) + " · saves to \(session.modeSaveDir)"
        case .toSQL:
            let q = session.sql
            return q.count == 0 ? "Leading zeros stay text (00123) · saves to \(session.modeSaveDir)" : counts(q.count, q.dupesRemoved) + (q.quoted ? " · quoted" : " · numbers") + " · saves to \(session.modeSaveDir)"
        case .timestamp:
            let ts = session.timestamp
            if let parsed = ts.parsed, let prec = ts.precision {
                return "Parsed \(parsed) (\(prec.mask)) · saves to \(session.modeSaveDir)"
            }
            return "Oracle TO_TIMESTAMP ± INTERVAL (min for timestamps, days for dates) · saves to \(session.modeSaveDir)"
        }
    }

    static func color(_ t: PrettyPrint.Token) -> Color {
        switch t {
        case .key, .tag: Color(red: 0.12, green: 0.40, blue: 0.80)
        case .string: Color(red: 0.12, green: 0.55, blue: 0.30)
        case .number, .attribute: Color(red: 0.78, green: 0.38, blue: 0.05)
        case .literal: Color(red: 0.62, green: 0.22, blue: 0.70)
        case .punct: .secondary
        case .comment: Color.secondary.opacity(0.7)
        }
    }

    static func highlighted(_ s: String) -> AttributedString {
        var out = AttributedString(s)
        for span in PrettyPrint.highlight(s) {
            guard let r = Range(span.range, in: s), let lo = AttributedString.Index(r.lowerBound, within: out), let hi = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lo..<hi].foregroundColor = color(span.token)
        }
        return out
    }

    // MARK: Find Window

    @ViewBuilder private var findWindow: some View {
        switch session.phase {
        case .countdown(let n):
            VStack(spacing: 10) {
                Text("\(n)").font(.system(size: 54, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(FindWindow.countdown(n)).font(.system(size: 14)).foregroundStyle(.secondary)
                Text("Move the pointer over the stuck window; this list is built when the count ends.").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .confirm(let pid):
            let c = session.candidates.first { $0.pid == pid }
            VStack(spacing: 10) {
                Image(systemName: "xmark.octagon").font(.system(size: 32)).foregroundStyle(.red)
                Text(c.map(FindWindow.confirm) ?? "Kill pid \(pid)?").font(.system(size: 15, weight: .medium))
                Text("Unsaved work in it is lost. ⏎ kills it, Esc goes back.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .killing:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .input, .list:
            if session.candidates.isEmpty {
                VStack(spacing: 8) {
                    Text("No window found").font(.system(size: 14, weight: .medium))
                    Text("Nothing was under the pointer. ⌘R tries again.").font(.system(size: 12)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(session.candidates.prefix(8).enumerated()), id: \.element.id) { i, c in
                        let on = i == session.selected
                        HStack(spacing: 10) {
                            Image(nsImage: NSRunningApplication(processIdentifier: c.pid)?.icon ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)!)
                                .resizable().frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.title.isEmpty ? c.app : "\(c.app) — \(c.title)").font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(c.detail).font(.system(size: 11)).opacity(0.75).lineLimit(1)
                            }
                            Spacer()
                        }
                        .foregroundStyle(on ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 10).frame(height: Self.rowHeight)
                        .background(on ? LensInk.highlight : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                        .onTapGesture { session.selected = i }
                    }
                }
                .padding(12)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}
