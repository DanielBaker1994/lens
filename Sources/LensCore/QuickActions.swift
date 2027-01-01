import Foundation

/// One row of the ⌘K action menu (Raycast style): what it does, the key that does it elsewhere, and why it may be off.
/// Usage: `QuickAction(id: "ssh.download", title: "SCP ↓ Download from Server", symbol: "arrow.down.doc", shortcut: "⌘2")`
public struct QuickAction: Identifiable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var subtitle: String?
    /// SF Symbol name
    public var symbol: String
    /// shown as right-aligned keycaps: "⌘1", "⌃C", "⏎"
    public var shortcut: String?
    /// optional lightweight section label
    public var section: String?
    /// non-nil: the row is dimmed, cannot be selected or run, and the reason is shown
    public var disabledReason: String?
    /// extra words the search matches
    public var keywords: [String]
    /// listed only while something is typed (the apps of Open With: ⌘K → `textedit` → ⏎ without a long list)
    public var searchOnly: Bool
    /// an app's path: the row shows that app's own icon instead of the symbol (Open With)
    public var appPath: String?

    public init(id: String, title: String, subtitle: String? = nil, symbol: String, shortcut: String? = nil,
                section: String? = nil, disabledReason: String? = nil, keywords: [String] = [], searchOnly: Bool = false, appPath: String? = nil) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.symbol = symbol; self.shortcut = shortcut
        self.section = section; self.disabledReason = disabledReason; self.keywords = keywords; self.searchOnly = searchOnly; self.appPath = appPath
    }

    public var isEnabled: Bool { disabledReason == nil }
}

/// The search box of the ⌘K menu: every word typed must match the title, subtitle, a keyword or the shortcut
/// (substring first, letters in order as a fallback for the title), best matches first, equal ones in their given order.
/// Usage: `QuickActionFilter.filter(actions, query: "dwn")` → [SCP ↓ Download…]
public enum QuickActionFilter {
    public static func filter(_ actions: [QuickAction], query: String) -> [QuickAction] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return actions.filter { !$0.searchOnly } }
        var scored: [(Int, Int, QuickAction)] = []
        for (i, a) in actions.enumerated() {
            var total = 0
            var ok = true
            for w in words {
                guard let s = score(a, word: w) else { ok = false; break }
                total += s
            }
            if ok { scored.append((total, i, a)) }
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.map { $0.2 }
    }

    private static func score(_ a: QuickAction, word w: String) -> Int? {
        let title = a.title.lowercased()
        if title.hasPrefix(w) { return 100 }
        if title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(w) }) { return 80 }
        if title.contains(w) { return 60 }
        if let k = a.keywords.first(where: { $0.lowercased().contains(w) }) { return k.lowercased().hasPrefix(w) ? 50 : 40 }
        if let s = a.subtitle?.lowercased(), s.contains(w) { return 30 }
        if let s = a.shortcut?.lowercased(), s.contains(w) { return 25 }
        if w.count >= 2, isSubsequence(w, of: title) { return 10 }
        return nil
    }

    private static func isSubsequence(_ w: String, of s: String) -> Bool {
        var it = s.makeIterator()
        for c in w { var found = false; while let n = it.next() { if n == c { found = true; break } }; if !found { return false } }
        return true
    }
}

/// ↑ ↓ ⌃P ⌃N in the ⌘K menu: disabled rows are skipped.
public enum QuickActionCursor {
    /// the first enabled row (nil when none is)
    public static func first(_ list: [QuickAction]) -> Int? { list.firstIndex { $0.isEnabled } }
    /// one step `delta` (+1 down, -1 up) from `from`, skipping disabled rows; stays put at the ends; nil when nothing is enabled
    public static func move(_ list: [QuickAction], from: Int, delta: Int) -> Int? {
        guard let start = first(list) else { return nil }
        guard list.indices.contains(from) else { return start }
        var i = from + (delta >= 0 ? 1 : -1)
        while list.indices.contains(i) { if list[i].isEnabled { return i }; i += delta >= 0 ? 1 : -1 }
        return from
    }
}

/// What ⌘K is scoped to on the Tools list: the highlighted row.
public enum QuickRowKind: Equatable, Sendable {
    case sshScp, grammar, formatText, other

    public static func of(run: String, id: String) -> QuickRowKind {
        if run == ToolRows.sshScpRun { return .sshScp }
        if id == GrammarFast.actionID { return .grammar }
        if run == PasteTool.formatText.run { return .formatText }
        return .other
    }
}

/// The rows of the ⌘K menu for each place it opens (pure; `LensApp+QuickActions` runs them by `id`).
public enum QuickCatalog {
    public static let keysID = "keys", logsID = "logs"

    static let keysRow = QuickAction(id: keysID, title: "Keyboard Shortcuts…", symbol: "keyboard", shortcut: "⌘/", section: "Lens", keywords: ["keys", "help"])
    static let logsRow = QuickAction(id: logsID, title: "View Logs", subtitle: "~/Library/Logs/lens/lens.log", symbol: "doc.plaintext", keywords: ["log", "lens.log", "errors", "debug"])
    static let serversRow = QuickAction(id: "ssh.servers", title: "Edit Servers & Folders…", subtitle: "~/external/lens/ssh.ini", symbol: "server.rack", section: "Config", keywords: ["ssh.ini", "hosts", "folders"])
    static let configRow = QuickAction(id: "ssh.config", title: "Edit SSH Config…", subtitle: "~/.ssh/config", symbol: "doc.text", keywords: ["ssh_config", "hosts"])

    /// Tools list, the highlighted row. `path`/`localPath` for a path row.
    public static func toolsRow(kind: QuickRowKind, title: String, path: Bool = false, localPath: Bool = false, lastLine: String = GrammarLastResult.none) -> [QuickAction] {
        switch kind {
        case .sshScp:
            return [QuickAction(id: "open", title: "Open SSH & SCP", symbol: "terminal", shortcut: "⏎")]
                + panelModes(shortcuts: true) + [serversRow, configRow]
        case .grammar:
            return [QuickAction(id: "open", title: "Open \(title)", symbol: "wand.and.sparkles", shortcut: "⏎"),
                    QuickAction(id: "grammar.open.sonnet", title: "Open with Sonnet", symbol: "sparkle", keywords: ["engine", "model"]),
                    QuickAction(id: "grammar.open.haiku", title: "Open with Haiku", symbol: "bolt", keywords: ["engine", "model", "fast"]),
                    QuickAction(id: "grammar.edit-prompt", title: "Edit Grammar Prompt…", symbol: "pencil", keywords: ["claude.md", "instructions"])]
                + grammarStatusRows(lastLine: lastLine) + [keysRow, logsRow]
        case .formatText:
            return formatModes(section: nil) + [keysRow, logsRow]
        case .other:
            var out = [QuickAction(id: "open", title: "Run \(title)", symbol: "return", shortcut: "⏎")]
            if path {
                out.append(QuickAction(id: "path.copy", title: "Copy Full Path", symbol: "link", shortcut: "⌃C", keywords: ["path"]))
                if localPath { out.append(QuickAction(id: "path.reveal", title: "Reveal in Finder", symbol: "folder", keywords: ["show"])) }
            }
            return out + [keysRow, logsRow]
        }
    }

    /// Inside `Grammar fast…` (Raycast-grouped: Polish + Copy + Engines together, then View & History, then Prompt & Data; no ⌘1 / ⌘2 clutter).
    /// The last-result line, Test Claude and Show Files: the same rows in the Grammar ⚙ menu, ⌘K on the Tools row and ⌘K in the window.
    public static func grammarStatusRows(lastLine: String) -> [QuickAction] {
        [QuickAction(id: "grammar.last", title: lastLine, symbol: "clock", section: "Claude", disabledReason: "Last result", keywords: ["status", "result", "last"]),
         QuickAction(id: "grammar.test", title: "Test Claude", subtitle: "a tiny sample · shows the time or the problem", symbol: "checkmark.seal", keywords: ["check", "sign in", "connection", "try"]),
         QuickAction(id: "grammar.files", title: "Show Files", subtitle: "the folder of saved results", symbol: "folder", keywords: ["results", "reveal", "finder"])]
    }

    /// `running`: the polish shown is going on (Cancel); `canRetry`: the entry shown failed (Retry). Other polishes may run meanwhile.
    public static func grammar(engine: GrammarEngine, copyButtons: [GrammarCopy.Format], hasHistory: Bool, showPrompt: Bool, showHistory: Bool, busy running: Bool,
                               showingOriginal: Bool? = nil, canRetry: Bool = false, lastLine: String = GrammarLastResult.none) -> [QuickAction] {
        var out = [QuickAction(id: "grammar.polish", title: "Polish Now", symbol: "wand.and.sparkles", shortcut: "⌘⏎", section: "Polish",
                               disabledReason: running ? "This text is being polished" : nil, keywords: ["run", "fix"])]
        if canRetry { out.append(QuickAction(id: "grammar.retry", title: "Retry", symbol: "arrow.clockwise", shortcut: "⌘⏎", keywords: ["again", "failed", "error"])) }
        if running { out.append(QuickAction(id: "grammar.cancel", title: "Cancel Polish", symbol: "xmark.circle", keywords: ["stop", "abort"])) }
        // the same buttons as the result screen: one Copy for plain prose; Email · Webex · Markdown for a Markdown result
        for (i, f) in copyButtons.enumerated() {
            out.append(QuickAction(id: "grammar.copy.\(f.rawValue)", title: f.title, symbol: "doc.on.doc", shortcut: i == 0 ? "⌃C" : nil, keywords: ["clipboard", "copy", "paste"]))
        }
        for e in GrammarEngine.allCases {
            out.append(QuickAction(id: "grammar.engine.\(e.rawValue)", title: "Use \(e.title)", subtitle: e == engine ? "In use" : nil,
                                   symbol: e == engine ? "checkmark.circle" : "cpu", keywords: ["engine", "model"]))
        }
        out += [QuickAction(id: "grammar.prompt", title: showPrompt ? "Close Prompt Preview" : "Preview Prompt", symbol: "doc.text",
                            section: "View & History", keywords: ["instructions", "markdown"])]
        // only while a result is shown (`showingOriginal` nil = none)
        if let showingOriginal {
            out.append(QuickAction(id: "grammar.original", title: showingOriginal ? GrammarChanges.showPolished : GrammarChanges.showOriginal, symbol: "arrow.uturn.backward",
                                   shortcut: "⌘D", keywords: ["diff", "changes", "changed", "before", "compare"]))
        }
        out += [QuickAction(id: "grammar.history", title: showHistory ? "Hide History Rail" : "Show History Rail", symbol: "sidebar.left", keywords: ["past", "polishes"]),
                QuickAction(id: "grammar.new", title: "New Polish", symbol: "plus", keywords: ["clear", "empty"]),
                QuickAction(id: "grammar.outlook", title: "Open as Outlook Draft", symbol: "envelope", keywords: ["email", "mail"]),
                QuickAction(id: "grammar.edit-prompt", title: "Edit Grammar Prompt…", symbol: "pencil", section: "Prompt & Data", keywords: ["claude.md", "instructions"])]
        out += grammarStatusRows(lastLine: lastLine)
        if hasHistory { out.append(QuickAction(id: "grammar.clear-history", title: "Clear Grammar History", symbol: "trash", keywords: ["delete", "forget"])) }
        return out
    }

    /// Inside SSH & SCP (`.sshForm` / `.scpLine`).
    public static func ssh(mode: SSHPanelMode) -> [QuickAction] {
        var out = panelModes(shortcuts: true, current: mode)
        if mode == .upload { out.append(QuickAction(id: "scp.pick", title: "Pick Files…", symbol: "doc.badge.plus", shortcut: "⌃O", keywords: ["choose", "send"])) }
        if mode != .ssh { out.append(QuickAction(id: "scp.swap", title: "Swap Direction", symbol: "arrow.up.arrow.down", shortcut: "⌃R", keywords: ["upload", "download"])) }
        return out + [serversRow, configRow, keysRow]
    }

    /// Inside Format Text (`mode`), Create File (`createFile`).
    public static func tool(_ tool: PasteTool, mode: FormatTextMode) -> [QuickAction] {
        switch tool {
        case .formatText:
            let table = mode == .table
            return formatModes(section: "Mode", current: mode) + [
                QuickAction(id: "tool.copy-close", title: "Copy & Close", subtitle: table ? "HTML for Outlook" : nil, symbol: "doc.on.clipboard", shortcut: "⌘⏎", section: "Result"),
                QuickAction(id: "tool.copy", title: "Copy Result", subtitle: table ? "as Markdown" : nil, symbol: "doc.on.doc", shortcut: "⌘⇧C", keywords: ["clipboard"]),
                QuickAction(id: "tool.save", title: table ? "Save as Markdown…" : "Save to File…", subtitle: "name bar, path is copied", symbol: "square.and.arrow.down", shortcut: "⌘S", section: "File", keywords: ["file", "write"]),
                QuickAction(id: "tool.find", title: "Find in Preview", symbol: "magnifyingglass", shortcut: "⌘F", section: "Preview", keywords: ["search", "highlight"]),
                QuickAction(id: "tool.expand", title: "Expand Preview", subtitle: "bigger window to demo", symbol: "arrow.up.left.and.arrow.down.right", keywords: ["pop out", "window", "demo", "large"]),
                keysRow]
        case .createFile:
            return [QuickAction(id: "tool.save", title: "Save File", subtitle: "path is copied", symbol: "square.and.arrow.down", shortcut: "⌘S", keywords: ["create", "write"]), keysRow, logsRow]
        case .findWindow:
            return [keysRow, logsRow]
        }
    }

    /// Recent Files / Recent Screenshots: the `RecentCommand` rows grouped Open · Copy · Pictures · Organize (the same groups as the
    /// right-click menu's dividers). `verb`: what ⏎ does in the app in front ("Open", or Attach / Paste path).
    /// `apps`: the apps that open every target (`Open With: <App>` rows, found only by typing), the default one first.
    public static func recent(_ groups: [(group: RecentCommand.Group, commands: [RecentCommand])], verb: String, apps: [OpenWithApp] = []) -> [QuickAction] {
        var out: [QuickAction] = []
        for g in groups {
            for (i, c) in g.commands.enumerated() {
                out.append(QuickAction(id: "recent.\(c.rawValue)", title: c.title(verb: verb), symbol: c.symbol, shortcut: c.hint(verb: verb),
                                       section: i == 0 ? g.group.rawValue : nil, keywords: c == .openWith ? ["app", "textedit", "xcode", "choose"] : []))
            }
        }
        return out + apps.map { openWithRow($0, searchOnly: true) } + [keysRow]   // no Open Settings…: it is not a file action, and ⌘K stays one screen tall
    }

    /// The rows of `Open With…`: every app, the default first and marked `(default)`.
    public static func openWith(_ apps: [OpenWithApp]) -> [QuickAction] {
        apps.enumerated().map { i, a in openWithRow(a, searchOnly: false, section: i == 0 ? "Open With" : nil) }
            + [QuickAction(id: openWithOtherID, title: "Other…", symbol: "ellipsis.circle", keywords: ["choose", "app", "browse"])]
    }

    public static let openWithPrefix = "openwith.", openWithOtherID = "openwith.other"

    static func openWithRow(_ a: OpenWithApp, searchOnly: Bool, section: String? = nil) -> QuickAction {
        QuickAction(id: openWithPrefix + a.path, title: "Open With: \(a.name)\(a.isDefault ? " (default)" : "")", symbol: "app", section: section,
                    keywords: [a.name, "open with"], searchOnly: searchOnly, appPath: a.path)
    }

    /// Inside the Chrome Tabs & Bookmarks view (`.chrome`): grouped actions for 1 or N marked/highlighted Tabs & Bookmarks.
    public static func chrome(targets: [ChromeItem], markedCount: Int = 0, scope: ChromeScope, folders: [ChromeBookmarkFolder] = []) -> [QuickAction] {
        var out: [QuickAction] = []
        let tabs = targets.filter(\.isTab)
        let bmURLs = ChromeBookmarks.bookmarkURLs(for: targets)
        let allURLs = ChromeBookmarks.resolvedURLs(for: targets)
        let allMDs = ChromeBookmarks.resolvedMarkdownLinks(for: targets)

        if targets.count == 1, let item = targets.first {
            switch item.kind {
            case .tab:
                out += [
                    QuickAction(id: "chrome.open", title: "Switch to Tab", symbol: "arrow.right.square", shortcut: "⏎", section: "Open"),
                    QuickAction(id: "chrome.copy-url", title: "Copy URL", symbol: "link", shortcut: "⌃C", section: "Copy", keywords: ["link", "address"]),
                    QuickAction(id: "chrome.copy-title", title: "Copy Title", symbol: "textformat", keywords: ["name"]),
                    QuickAction(id: "chrome.copy-md", title: "Copy Markdown Link", symbol: "doc.plaintext", keywords: ["markdown", "md"]),
                    QuickAction(id: "chrome.close-tab", title: "Close Tab", symbol: "xmark.circle", section: "Manage", keywords: ["kill", "remove"]),
                    QuickAction(id: "chrome.close-others", title: "Close Other Tabs in Window", symbol: "xmark.square", keywords: ["clean", "window"]),
                ]
            case .bookmark(let folder, let openTab):
                out.append(QuickAction(id: "chrome.open", title: "Open in New Tab", symbol: "plus.square", shortcut: "⏎", section: "Open"))
                if openTab != nil {
                    out.append(QuickAction(id: "chrome.switch-open", title: "Switch to Open Tab", symbol: "macwindow", keywords: ["jump", "tab"]))
                }
                out.append(QuickAction(id: "chrome.open-window", title: "Open in New Window", symbol: "macwindow.badge.plus", keywords: ["window"]))
                if !folder.isEmpty, let folderEntry = folders.first(where: { $0.path == folder }), folderEntry.bookmarks.count >= 2 {
                    let display = ChromeBookmarks.displayFolder(folder)
                    out.append(QuickAction(id: "chrome.open-folder", title: "Open All in “\(display)” (\(folderEntry.bookmarks.count))", symbol: "folder.fill", keywords: ["folder", "all", "open all", folder]))
                    out.append(QuickAction(id: "chrome.open-folder-window", title: "Open All in “\(display)” in New Window", symbol: "macwindow.badge.plus", keywords: ["folder", "all", "open all", "window", folder]))
                }
                out += [
                    QuickAction(id: "chrome.copy-url", title: "Copy URL", symbol: "link", shortcut: "⌃C", section: "Copy", keywords: ["link", "address"]),
                    QuickAction(id: "chrome.copy-title", title: "Copy Title", symbol: "textformat", keywords: ["name"]),
                    QuickAction(id: "chrome.copy-md", title: "Copy Markdown Link", symbol: "doc.plaintext", keywords: ["markdown", "md"]),
                ]
            case .moreTabs:
                out.append(QuickAction(id: "chrome.open", title: "Show All Open Tabs", symbol: "globe", shortcut: "⏎", section: "Open"))
            case .allowFullDiskAccess:
                out.append(QuickAction(id: "chrome.open", title: "Open Full Disk Access Settings…", symbol: "lock.open", shortcut: "⏎", section: "Permissions"))
            }
        } else if targets.count >= 2 {
            let n = targets.count
            if !bmURLs.isEmpty {
                out.append(QuickAction(id: "chrome.open", title: "Open \(bmURLs.count) Bookmark\(bmURLs.count == 1 ? "" : "s") in New Tabs", symbol: "plus.square.on.square", shortcut: "⏎", section: "Open"))
                out.append(QuickAction(id: "chrome.open-window", title: "Open \(allURLs.count) in New Window", symbol: "macwindow.badge.plus", keywords: ["window"]))
            } else if !allURLs.isEmpty {
                out.append(QuickAction(id: "chrome.open-window", title: "Open \(allURLs.count) in New Window", symbol: "macwindow.badge.plus", section: "Open", keywords: ["window"]))
            }
            if !allURLs.isEmpty {
                out += [
                    QuickAction(id: "chrome.copy-url", title: "Copy \(allURLs.count) URL\(allURLs.count == 1 ? "" : "s")", symbol: "link", shortcut: "⌃C", section: "Copy", keywords: ["link", "address"]),
                    QuickAction(id: "chrome.copy-title", title: "Copy \(n) Titles", symbol: "textformat", keywords: ["name"]),
                    QuickAction(id: "chrome.copy-md", title: "Copy \(allMDs.count) Markdown Link\(allMDs.count == 1 ? "" : "s")", symbol: "doc.plaintext", keywords: ["markdown", "md"]),
                ]
            }
            if !tabs.isEmpty {
                out.append(QuickAction(id: "chrome.close-tab", title: "Close \(tabs.count) Tab\(tabs.count == 1 ? "" : "s")", symbol: "xmark.circle", section: "Manage", keywords: ["kill", "remove"]))
            }
        }
        if markedCount > 0 {
            out.append(QuickAction(id: "chrome.clear-marks", title: "Clear \(markedCount) Mark\(markedCount == 1 ? "" : "s")", symbol: "checkmark.square", section: tabs.isEmpty && targets.count >= 2 ? "Manage" : nil, keywords: ["unmark", "reset"]))
        }
        let scopes: [QuickAction] = ChromeScope.allCases.enumerated().map { i, s in
            QuickAction(id: "chrome.scope.\(s.rawValue)", title: s.title, subtitle: s == scope ? "Current scope" : nil,
                        symbol: s == .tabs ? "globe" : s == .bookmarks ? "bookmark" : "square.grid.2x2",
                        section: i == 0 ? "Scope" : nil)
        }
        return out + scopes + [keysRow]
    }

    /// Any other step: just the two lines every step has.
    public static func generic() -> [QuickAction] { [keysRow, logsRow] }

    private static func panelModes(shortcuts: Bool, current: SSHPanelMode? = nil) -> [QuickAction] {
        let rows: [(SSHPanelMode, String, String, String)] = [
            (.ssh, "ssh.connect", "SSH — Connect to Server", "terminal"),
            (.download, "ssh.download", "SCP ↓ Download from Server", "arrow.down.doc"),
            (.upload, "ssh.upload", "SCP ↑ Upload to Server", "arrow.up.doc"),
        ]
        return rows.map { m, id, title, sym in
            QuickAction(id: id, title: title, subtitle: m == current ? "Current mode" : nil, symbol: sym,
                        disabledReason: nil, keywords: m == .ssh ? ["login", "shell", "connect"] : m == .download ? ["scp", "fetch", "pull", "get"] : ["scp", "send", "put"])
        }
    }

    private static func formatModes(section: String?, current: FormatTextMode? = nil) -> [QuickAction] {
        return FormatTextMode.allCases.enumerated().map { i, m in
            let title = m == .table ? "Text to Table" : m.title
            let symbol: String
            switch m {
            case .prettyPrint: symbol = "text.alignleft"
            case .table: symbol = "tablecells"
            case .toGrep: symbol = "magnifyingglass"
            case .toSQL: symbol = "cylinder"
            case .timestamp: symbol = "clock"
            }
            return QuickAction(id: "format.\(m.rawValue)", title: title, subtitle: m == current ? "Current mode" : nil, symbol: symbol,
                               section: i == 0 ? section : nil)
        }
    }
}

/// An app that can open the targets of a Recent row (`NSWorkspace.urlsForApplications(toOpen:)`, resolved by the app).
public struct OpenWithApp: Equatable, Sendable {
    public let name: String
    public let path: String
    public let isDefault: Bool
    public init(name: String, path: String, isDefault: Bool = false) { self.name = name; self.path = path; self.isDefault = isDefault }

    /// The registered apps as rows: the default first, the rest by name, each app once, Lens itself never.
    public static func ordered(_ apps: [OpenWithApp], defaultPath: String?, excluding: Set<String> = []) -> [OpenWithApp] {
        var seen = Set<String>()
        let all = apps.filter { !excluding.contains($0.path) && seen.insert($0.path).inserted }
            .map { OpenWithApp(name: $0.name, path: $0.path, isDefault: $0.path == defaultPath) }
        return all.sorted { $0.isDefault != $1.isDefault ? $0.isDefault : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// The footer cue and the search placeholder of the ⌘K menu.
public enum QuickText {
    public static let footerCue = "⌘K Actions"
    public static let searchPlaceholder = "Search actions…"
}
