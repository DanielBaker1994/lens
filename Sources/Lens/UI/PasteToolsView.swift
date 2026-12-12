import LensCore
import SwiftUI

/// The Tools-pill steps that are not a list: Create File (name + paste box), Pretty Print (box + highlighted preview),
/// Text to Table (box + table preview), Find Window (countdown, then the candidate list). Shown by `PaletteView` in `.tool`.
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
        case .prettyPrint: return CGSize(width: w, height: box + 40 + 34)
        case .textTable: return CGSize(width: w, height: 160 + 40 + 230 + 34)
        case .findWindow:
            let n = max(1, min(session.candidates.count, 8))
            return CGSize(width: 600, height: session.phase == .list ? CGFloat(n) * rowHeight + 70 : 190)
        }
    }

    var body: some View {
        Group {
            switch session.tool {
            case .createFile: createFile
            case .prettyPrint: prettyPrint
            case .textTable: textTable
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
        .onChange(of: focus) { _, f in if let f, session.field != f { session.field = f } }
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
                if session.text.isEmpty { Text(placeholder).foregroundStyle(.tertiary).font(.system(size: 13)).padding(14).allowsHitTesting(false) }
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

    // MARK: Pretty Print

    private var prettyPrint: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                box(height: CGFloat(PasteTool.boxLines) * 20 + 16, placeholder: "Paste JSON or XML")
                preview.frame(height: CGFloat(PasteTool.boxLines) * 20 + 16)
            }
            HStack {
                Text(PrettyPrint.kind(of: session.text) == .text ? "JSON via jq · XML via xmllint" : "\(PrettyPrint.ext(session.text).uppercased()) · saves to \(session.saveDir)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                statusLine
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var preview: some View {
        Group {
            if let err = session.formatError {
                Text(err).font(.system(size: 12)).foregroundStyle(.orange).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if let f = session.formatted {
                ScrollView([.vertical, .horizontal]) {
                    Text(Self.highlighted(f)).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                Text("Formatted preview").foregroundStyle(.tertiary).font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08)))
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

    // MARK: Text to Table

    private var textTable: some View {
        let t = session.table
        return VStack(alignment: .leading, spacing: 8) {
            box(height: 160, placeholder: "Paste text: tabs, | pipes, commas, dashes, columns of spaces…")
            tablePreview(t)
            HStack {
                Text(t.isEmpty ? "No table yet" : "\(t.columns) columns · \(t.rows.count) rows · split on \(t.delimiterLabel)\(t.warnings.isEmpty ? "" : " · " + t.warnings.joined(separator: ", "))")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                statusLine
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func tablePreview(_ t: TextTable.Table) -> some View {
        let num = t.numericColumns
        return ScrollView([.vertical, .horizontal]) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(t.header.enumerated()), id: \.offset) { i, h in cell(h, bold: true, right: num[i]) }
                }
                ForEach(Array(t.rows.prefix(60).enumerated()), id: \.offset) { _, r in
                    GridRow { ForEach(Array(r.enumerated()), id: \.offset) { i, c in cell(c, bold: false, right: i < num.count && num[i]) } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(height: 230)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08)))
        .overlay { if t.isEmpty { Text("Table preview").foregroundStyle(.tertiary).font(.system(size: 13)) } }
    }

    private func cell(_ s: String, bold: Bool, right: Bool) -> some View {
        Text(s).font(.system(size: 12, weight: bold ? .semibold : .regular)).lineLimit(2)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(minWidth: 70, alignment: right ? .trailing : .leading)
            .background(bold ? Color.primary.opacity(0.07) : .clear)
            .overlay(Rectangle().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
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
