import Darwin
import Foundation

/// An entry in the palette: shown when its app/url/input/entity conditions fit the context.
/// Defined as `[[action]]` tables (defaults below, overridden by id in ~/external/lens/settings.toml).
public struct Action: Sendable, Equatable, Identifiable {
    public enum Input: String, Sendable {
        case none, selection, field, clipboard, entity
        /// files selected in Finder (⌘C → file URLs): {files}
        case files
        case selectionOrField = "selection-or-field"
        case underMouse = "under-mouse"
    }
    public enum Output: String, Sendable {
        /// preview, then Accept pastes over the selection (or the whole field)
        case replace
        case clipboard, show, none
    }
    /// Local vs. remote gating for `entity = "path"` actions.
    public enum PathScope: String, Sendable {
        /// Must exist locally (non-UNC)
        case local
        /// Must not exist locally (and non-UNC)
        case remote
        /// Exists locally, or UNC share (smb://)
        case openable
    }

    public var id: String
    public var title: String
    public var apps: [String] = []
    public var url: String?
    /// hide the row when the page's URL matches this regex (`not_url`): a browser row that leaves webmail to email rows
    public var notURL: String?
    public var input: Input = .none
    public var entity: EntityKind?
    /// Shell command (bash -c) with {file} {text} {entity} {target} {url} {app}, or a built-in `lens:NAME`.
    public var run: String
    /// Optional user-supplied rewrite instruction (expanded into an `mdgen polish` replace flow when `run` is omitted).
    public var prompt: String?
    public var output: Output = .none
    public var okExit: [Int32] = [0]
    /// `background = true`: runs as a job in the background (popup closes; output in Activity), like transfers
    public var background = false
    public var keywords: [String] = []
    public var enabled = true
    /// second step: pick one of these lines ({pick}); a shell command, or `lens:ssh-hosts`
    public var pick: String?
    /// a further pick that can use the first ({pick} inside it): its choice is {pick2}
    public var pick2: String?
    /// third step: type a value ({input}), prefilled with `askDefault`, with optional hint text in `askPlaceholder`
    public var ask: String?
    public var askDefault = ""
    public var askPlaceholder: String?
    /// replace without the preview (instant fixes)
    public var preview = true
    /// paste straight away when there is no quoted thread (a fresh draft); replies still get the preview
    public var instantUnlessReply = false
    /// the ask step may be left empty (Rewrite: ⏎ alone = polish)
    public var askOptional = false
    /// field inputs: the focused field's role must match (e.g. "AXTextArea" = message bodies, not search boxes)
    public var role: String?
    /// email: work on your message only (stop at the quoted reply/forward thread) and replace only that
    public var mineOnly = false
    /// email: send the text with its line breaks as they are (grammar fixes), instead of one paragraph per line
    public var keepLines = false
    /// email reply: only offer when EmailSplit finds a quoted thread, and pass the thread as read-only context
    public var replyContext = false
    /// clipboard: only offer when the clipboard holds Markdown (headings, **bold**, lists, links, code fences)
    public var clipboardMarkdown = false
    /// clipboard: only offer when the clipboard's text is a table (`TextTable.looksLikeTable`)
    public var clipboardTable = false
    /// after the text is produced: a command that turns {file} (markdown) into Outlook HTML at {base}.email.html
    public var htmlRun: String?
    /// shown only when the capability is there ("webex", "jira_url"), or only when it is missing ("!webex")
    public var needs: String?
    /// path entity gating: "local" (exists on disk), "remote" (not on disk), "openable" (local or UNC)
    public var pathScope: PathScope?
    /// files input gating: require selected files to match these lowercase extensions (e.g. ["md", "markdown"])
    public var fileExtensions: [String] = []
    /// added to the row's score: `priority = 10` puts a row above the entity rows of its app (Mark files on screen)
    public var priority = 0
    /// SF Symbol for the palette row (`icon = "paperclip"`); nil falls back to the action's kind (`Action.fallbackIcon`)
    public var icon: String?

    public init(id: String, title: String, run: String) {
        self.id = id
        self.title = title
        self.run = run
    }

    /// The palette row's symbol: the action's own icon, else one for what it does or acts on (never a Terminal glyph:
    /// a row must not claim an app it isn't for).
    public func symbol(for entity: Entity?) -> String {
        if let icon { return icon }
        switch entity?.kind {
        case .path: return "doc"
        case .url: return "link"
        case .jira: return "ticket"
        case .email: return "envelope"
        case nil: break
        }
        if input == .files { return "doc.on.doc" }
        switch output {
        case .replace: return "sparkles"
        case .clipboard: return "doc.on.clipboard"
        case .show: return "text.alignleft"
        case .none: return "arrow.right.circle"
        }
    }

    /// The action applied to one entity: its title with {entity} filled in (paths: `~`, shortened on whole folders).
    public func titled(for entity: Entity?, home: String = NSHomeDirectory()) -> String {
        guard let entity else { return title }
        let value = entity.kind == .path ? PathDisplay(entity.value, home: home).compact(40) : AppContext.short(entity.value, 40)
        return title.replacingOccurrences(of: "{entity}", with: value)
    }
}

/// One palette row: an action, plus the entity it acts on.
public struct PaletteItem: Sendable, Equatable, Identifiable {
    public let action: Action
    public let entity: Entity?
    public let score: Int
    public init(action: Action, entity: Entity?, score: Int) { self.action = action; self.entity = entity; self.score = score }
    public var id: String { action.id + "|" + (entity?.value ?? "") }
    public var title: String { action.titled(for: entity) }
    /// Path rows: name + folder for the two-part row, full path for the tooltip; nil for other entities.
    public var path: PathDisplay? { entity?.kind == .path ? PathDisplay(entity!.value) : nil }
}

public enum ActionConfig {
    public struct Loaded: Sendable {
        public var actions: [Action]
        public var settings: [String: TOMLValue]
        public var errors: [String]
        /// the `[hotkeys]` table (palette, screenshot, here, recent, shots, tools)
        public var hotkeys: [String: TOMLValue] = [:]
        /// the `[screenshot]` / `[pane-shot]` tables (lens-shot's settings, Bansho's keys)
        public var shot: [String: [String: TOMLValue]] = [:]
        /// the `[recent]` table (`ignore`, `days`, `limit`: the Recent pill)
        public var recent: [String: TOMLValue] = [:]
        /// the `[theme]` table (panel colours, Bansho's keys)
        public var theme: [String: TOMLValue] = [:]
    }

    /// Defaults, then the user's file: same id replaces the default, `enabled = false` hides it.
    public static func load(user text: String?) -> Loaded {
        var errors: [String] = []
        var actions = (try? decode(MiniTOML.parse(DefaultActions.toml), errors: &errors)) ?? []
        var settings: [String: TOMLValue] = [:]
        var hotkeys: [String: TOMLValue] = [:]
        var shot: [String: [String: TOMLValue]] = [:]
        var recent: [String: TOMLValue] = [:]
        var theme: [String: TOMLValue] = [:]
        if let text {
            do {
                let doc = try MiniTOML.parse(text)
                settings = doc.top
                hotkeys = doc.tables["hotkeys"]?.first ?? [:]
                recent = doc.tables["recent"]?.first ?? [:]
                theme = doc.tables["theme"]?.first ?? [:]
                for name in ShotHelper.configSections { if let t = doc.tables[name]?.first { shot[name] = t } }
                for a in decode(doc, errors: &errors) {
                    if let i = actions.firstIndex(where: { $0.id == a.id }) { actions[i] = a } else { actions.append(a) }
                }
            } catch {
                errors.append("settings.toml \(error)")
            }
        }
        return Loaded(actions: actions.filter(\.enabled), settings: settings, errors: errors, hotkeys: hotkeys, shot: shot, recent: recent, theme: theme)
    }

    static func decode(_ doc: TOMLDoc, errors: inout [String]) -> [Action] {
        var out: [Action] = []
        for (n, t) in (doc.tables["action"] ?? []).enumerated() {
            guard let id = t["id"]?.string, let title = t["title"]?.string else {
                errors.append("action #\(n + 1): needs id and title"); continue
            }
            var a = Action(id: id, title: title, run: "")
            a.enabled = t["enabled"]?.bool ?? true
            a.apps = t["apps"]?.strings ?? []
            a.url = t["url"]?.string
            a.notURL = t["not_url"]?.string
            a.keywords = t["keywords"]?.strings ?? []
            if let re = a.url, (try? NSRegularExpression(pattern: re)) == nil {
                errors.append("action \(id): bad url regex"); continue
            }
            let rawRun = t["run"]?.string
            let rawPrompt = t["prompt"]?.string
            if let r = rawRun, !r.isEmpty, let p = rawPrompt, !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("action \(id): set either run or prompt, not both"); continue
            }
            if let rawPrompt {
                let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    if a.enabled { errors.append("action \(id): prompt cannot be empty"); continue }
                } else {
                    a.prompt = trimmed
                    let expanded = PromptAction.expand(prompt: trimmed, apps: a.apps, url: a.url)
                    a.run = expanded.run
                    a.input = expanded.input
                    a.output = expanded.output
                    a.okExit = expanded.okExit
                    a.mineOnly = expanded.mineOnly
                    a.role = expanded.role
                    a.htmlRun = expanded.htmlRun
                }
            } else if let rawRun, !rawRun.isEmpty {
                a.run = rawRun
            } else if a.enabled {
                errors.append("action \(id): needs run or prompt"); continue
            }
            if let v = t["input"]?.string {
                guard let i = Action.Input(rawValue: v) else { errors.append("action \(id): unknown input '\(v)'"); continue }
                a.input = i
            }
            if let v = t["output"]?.string {
                guard let o = Action.Output(rawValue: v) else { errors.append("action \(id): unknown output '\(v)'"); continue }
                a.output = o
            }
            if let v = t["entity"]?.string {
                guard let k = EntityKind(rawValue: v) else { errors.append("action \(id): unknown entity '\(v)'"); continue }
                a.entity = k
                a.input = .entity
            }
            a.pick = t["pick"]?.string
            a.pick2 = t["pick2"]?.string
            a.ask = t["ask"]?.string
            a.askDefault = t["ask_default"]?.string ?? ""
            a.askPlaceholder = t["ask_placeholder"]?.string
            if let v = t["preview"]?.bool { a.preview = v }
            if let v = t["instant_unless_reply"]?.bool { a.instantUnlessReply = v }
            if let v = t["ask_optional"]?.bool { a.askOptional = v }
            if let v = t["role"]?.string { a.role = v }
            if let v = t["mine_only"]?.bool { a.mineOnly = v }
            if let v = t["keep_lines"]?.bool { a.keepLines = v }
            if let v = t["reply_context"]?.bool { a.replyContext = v }
            if let v = t["clipboard_markdown"]?.bool { a.clipboardMarkdown = v }
            if let v = t["clipboard_table"]?.bool { a.clipboardTable = v }
            if let v = t["html_run"]?.string { a.htmlRun = v }
            a.needs = t["needs"]?.string
            if let v = t["path_scope"]?.string {
                guard let ps = Action.PathScope(rawValue: v) else { errors.append("action \(id): unknown path_scope '\(v)'"); continue }
                a.pathScope = ps
            }
            a.fileExtensions = (t["file_ext"]?.strings ?? []).map { $0.lowercased() }
            if let codes = t["ok_exit"]?.ints, !codes.isEmpty { a.okExit = codes.map { Int32($0) } }
            if let v = t["background"]?.bool { a.background = v }
            if let v = t["priority"]?.int { a.priority = v }
            if let v = t["icon"]?.string, !v.isEmpty { a.icon = v }
            out.append(a)
        }
        return out
    }
}

public enum ActionMatcher {
    /// Palette rows that fit `ctx`, best first. Entity actions get one row per matching entity.
    public static func items(_ actions: [Action], for ctx: AppContext,
                             fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [PaletteItem] {
        var out: [PaletteItem] = []
        for a in actions {
            if !a.apps.isEmpty && !a.apps.contains(where: { $0 == ctx.bundleID || $0 == ctx.appName }) { continue }
            let isBrowser = DefaultActions.browserIDs.contains(ctx.bundleID)
            if let re = a.url, a.apps.isEmpty || isBrowser {
                guard let url = ctx.url, url.range(of: re, options: .regularExpression) != nil else { continue }
            }
            if let re = a.notURL, let url = ctx.url, url.range(of: re, options: .regularExpression) != nil { continue }
            if let n = a.needs {
                let has = ctx.capabilities.contains(n.hasPrefix("!") ? String(n.dropFirst()) : n)
                if n.hasPrefix("!") ? has : !has { continue }
            }
            if a.replyContext && !ctx.hasQuotedThread { continue }
            if a.clipboardMarkdown && !ctx.clipboardHasMarkdown { continue }
            if a.clipboardTable && !ctx.clipboardHasTable { continue }
            var score = a.priority
            if !a.apps.isEmpty { score += 4 }
            if a.url != nil { score += 4 }
            if a.clipboardMarkdown && ctx.clipboardHasMarkdown {
                score += (ctx.fieldLength == 0 ? 5 : 3)
            }
            switch a.input {
            case .entity:
                guard let kind = a.entity else { continue }
                for e in ctx.entities where e.kind == kind {
                    if kind == .path, let scope = a.pathScope {
                        switch scope {
                        case .local: if e.isUNC || ctx.inRemoteShell || !fileExists(e.target) { continue }
                        case .remote: if e.isUNC || (!ctx.inRemoteShell && fileExists(e.target)) { continue }
                        case .openable: if !e.isUNC && !fileExists(e.target) { continue }
                        }
                    }
                    out.append(PaletteItem(action: a, entity: e, score: score + 8))
                }
                continue
            case .selection:
                if ctx.hasSelection { score += 3 } else if ctx.selectionReliable { continue }
            case .field:
                guard roleFits(a, ctx) else { continue }
                if ctx.focusedEditable { score += 2 } else if ctx.selectionReliable { continue }
            case .selectionOrField:
                if ctx.hasSelection { score += 3 } else if !roleFits(a, ctx) { continue } else if ctx.focusedEditable { score += 2 } else if ctx.selectionReliable { continue }
            case .underMouse:
                guard let m = ctx.underMouse, !m.isEmpty else { continue }
                score += 2
            case .files:
                guard !a.apps.isEmpty else { continue }   // only where an app says files are selectable (Finder)
                if ctx.selectedFilesReliable && ctx.selectedFiles.isEmpty { continue }
                if !a.fileExtensions.isEmpty && (ctx.selectedFilesReliable || !ctx.selectedFiles.isEmpty) {
                    guard !ctx.selectedFiles.isEmpty,
                          ctx.selectedFiles.allSatisfy({ a.fileExtensions.contains(URL(fileURLWithPath: $0).pathExtension.lowercased()) })
                    else { continue }
                }
            case .clipboard:
                if a.role != nil {
                    guard roleFits(a, ctx) else { continue }
                    if ctx.focusedEditable { score += 2 } else if ctx.selectionReliable { continue }
                }
            case .none:
                break
            }
            out.append(PaletteItem(action: a, entity: nil, score: score))
        }
        // stable: higher score first, then file order
        return out.enumerated().sorted { l, r in
            l.element.score != r.element.score ? l.element.score > r.element.score : l.offset < r.offset
        }.map(\.element)
    }

    static func roleFits(_ a: Action, _ ctx: AppContext) -> Bool {
        guard let re = a.role else { return true }
        guard let r = ctx.focusedRole else { return !ctx.selectionReliable }   // unknown role (no AX): don't hide
        return r.range(of: re, options: .regularExpression) != nil
    }

    /// Multi-token match: each word fuzzy-matches the title + keywords, or is a plain substring of the whole entity
    /// (untrimmed path, also with ~ expanded), so `LaunchAgents` or `Users` finds a row whose title shows only
    /// `~/…/x` without loose subsequence hits across long paths. Empty query keeps the original order.
    public static func filter(_ items: [PaletteItem], query: String) -> [PaletteItem] {
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return items }
        var ranked: [(index: Int, score: Int, item: PaletteItem)] = []
        for (i, item) in items.enumerated() {
            let base = item.title + " " + item.action.keywords.joined(separator: " ")
            let whole = entityText(item).lowercased()
            var total = 0
            for t in tokens {
                guard let s = FuzzyMatch.score(t, in: base) ?? (whole.contains(t) ? 60 : nil) else { total = -1; break }
                total += s
            }
            if total >= 0 { ranked.append((i, total, item)) }
        }
        return ranked.sorted { l, r in l.score != r.score ? l.score > r.score : l.index < r.index }.map(\.item)
    }

    static func entityText(_ item: PaletteItem) -> String {
        guard let e = item.entity else { return "" }
        return e.kind == .path && e.target != e.value ? e.value + " " + e.target : e.value
    }
}

public enum Template {
    /// Fills {name} placeholders with shell-quoted values; unknown names stay as written.
    /// `raw` names are inserted as written (already-quoted lists such as {files}).
    public static func expand(_ run: String, _ values: [String: String], raw: Set<String> = []) -> String {
        var out = ""
        var i = run.startIndex
        while i < run.endIndex {
            if run[i] == "{", let close = run[i...].firstIndex(of: "}") {
                let name = String(run[run.index(after: i)..<close])
                if let v = values[name] {
                    out += raw.contains(name) ? v : quote(v)
                    i = run.index(after: close)
                    continue
                }
            }
            out.append(run[i])
            i = run.index(after: i)
        }
        return out
    }

    public static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// True when the command reads the input file (so the result is the file read back).
    public static func usesFile(_ run: String) -> Bool { run.contains("{file}") }
}

/// Host aliases from ~/.ssh/config and the files it Includes (with glob expansion, no wildcards), in file order.
/// Usage: `SSHHosts.list(configText: text, read: { path in try? String(contentsOfFile: path) })`
public enum SSHHosts {
    public static func expandGlob(_ pattern: String) -> [String] {
        guard pattern.contains("*") || pattern.contains("?") || pattern.contains("[") else { return [pattern] }
        var gt = glob_t()
        defer { globfree(&gt) }
        guard glob(pattern, GLOB_TILDE, nil, &gt) == 0 else { return [] }
        var out: [String] = []
        for i in 0..<Int(gt.gl_matchc) {
            if let cstr = gt.gl_pathv[i] { out.append(String(cString: cstr)) }
        }
        return out
    }

    public static func list(configText: String, home: String = NSHomeDirectory(),
                            read: (String) -> String?,
                            expand: (String) -> [String] = expandGlob,
                            depth: Int = 0) -> [String] {
        var out: [String] = []
        for raw in configText.components(separatedBy: "\n") {
            let noComment = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
            let line = noComment.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" }).map(String.init)
            guard parts.count >= 2 else { continue }
            switch parts[0].lowercased() {
            case "host":
                out += parts.dropFirst().filter { !$0.contains("*") && !$0.contains("?") && !$0.hasPrefix("!") }
            case "include" where depth < 3:
                for inc in parts.dropFirst() {
                    var path = inc.hasPrefix("~") ? home + inc.dropFirst() : inc
                    if !path.hasPrefix("/") { path = home + "/.ssh/" + path }
                    for resolved in expand(path) {
                        if let text = read(resolved) {
                            out += list(configText: text, home: home, read: read, expand: expand, depth: depth + 1)
                        }
                    }
                }
            default: break
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}

/// One row of a pick step: `title<TAB>value` (value defaults to the title).
public struct PickOption: Sendable, Equatable, Hashable {
    public let title: String
    public let value: String
    public init(title: String, value: String? = nil) { self.title = title; self.value = value ?? title }

    public static func parse(_ line: String) -> PickOption {
        let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
        return parts.count == 2 ? PickOption(title: parts[0], value: parts[1]) : PickOption(title: line)
    }

    public static func filter(_ options: [PickOption], query: String) -> [PickOption] {
        FuzzyMatch.filter(options, query: query, text: \.title)
    }
}
