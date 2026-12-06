import Foundation

/// An entry in the palette: shown when its app/url/input/entity conditions fit the context.
/// Defined as `[[action]]` tables (defaults below, overridden by id in ~/external/lens.toml).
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
    /// hidden when the browser URL matches (e.g. the mail sites that have their own email action)
    public var notURL: String?
    public var input: Input = .none
    public var entity: EntityKind?
    /// Shell command (bash -c) with {file} {text} {entity} {target} {url} {app}, or a built-in `lens:NAME`.
    public var run: String
    public var output: Output = .none
    public var okExit: [Int32] = [0]
    public var keywords: [String] = []
    public var enabled = true
    /// second step: pick one of these lines ({pick}); a shell command, or `lens:ssh-hosts`
    public var pick: String?
    /// a further pick that can use the first ({pick} inside it): its choice is {pick2}
    public var pick2: String?
    /// third step: type a value ({input}), prefilled with `askDefault`
    public var ask: String?
    public var askDefault = ""
    /// replace without the preview (instant fixes)
    public var preview = true
    /// only when a button near the mouse matches this regex (title/description); run = "lens:press"
    public var press: String?
    /// field inputs: the focused field's role must match (e.g. "AXTextArea" = message bodies, not search boxes)
    public var role: String?
    /// email: work on your message only (stop at the quoted reply/forward thread) and replace only that
    public var mineOnly = false
    /// after the text is produced: a command that turns {file} (markdown) into Outlook HTML at {base}.email.html
    public var htmlRun: String?
    /// shown only when the capability is there ("webex", "jira_url"), or only when it is missing ("!webex")
    public var needs: String?
    /// path entity gating: "local" (exists on disk), "remote" (not on disk), "openable" (local or UNC)
    public var pathScope: PathScope?
    /// files input gating: require selected files to match these lowercase extensions (e.g. ["md", "markdown"])
    public var fileExtensions: [String] = []

    public init(id: String, title: String, run: String) {
        self.id = id
        self.title = title
        self.run = run
    }

    /// The action applied to one entity: its title with {entity} filled in.
    public func titled(for entity: Entity?) -> String {
        guard let entity else { return title }
        return title.replacingOccurrences(of: "{entity}", with: AppContext.short(entity.value, 40))
    }
}

/// One palette row: an action, plus the entity it acts on.
public struct PaletteItem: Sendable, Equatable, Identifiable {
    public let action: Action
    public let entity: Entity?
    public let score: Int
    public var id: String { action.id + "|" + (entity?.value ?? "") }
    public var title: String { action.titled(for: entity) }
}

public enum ActionConfig {
    public struct Loaded: Sendable {
        public var actions: [Action]
        public var settings: [String: TOMLValue]
        public var errors: [String]
    }

    /// Defaults, then the user's file: same id replaces the default, `enabled = false` hides it.
    public static func load(user text: String?) -> Loaded {
        var errors: [String] = []
        var actions = (try? decode(MiniTOML.parse(DefaultActions.toml), errors: &errors)) ?? []
        var settings: [String: TOMLValue] = [:]
        if let text {
            do {
                let doc = try MiniTOML.parse(text)
                settings = doc.top
                for a in decode(doc, errors: &errors) {
                    if let i = actions.firstIndex(where: { $0.id == a.id }) { actions[i] = a } else { actions.append(a) }
                }
            } catch {
                errors.append("lens.toml \(error)")
            }
        }
        return Loaded(actions: actions.filter(\.enabled), settings: settings, errors: errors)
    }

    static func decode(_ doc: TOMLDoc, errors: inout [String]) -> [Action] {
        var out: [Action] = []
        for (n, t) in (doc.tables["action"] ?? []).enumerated() {
            guard let id = t["id"]?.string, let title = t["title"]?.string else {
                errors.append("action #\(n + 1): needs id and title"); continue
            }
            var a = Action(id: id, title: title, run: t["run"]?.string ?? "")
            a.enabled = t["enabled"]?.bool ?? true
            if a.run.isEmpty && a.enabled { errors.append("action \(id): needs run"); continue }
            a.apps = t["apps"]?.strings ?? []
            a.url = t["url"]?.string
            a.notURL = t["not_url"]?.string
            a.keywords = t["keywords"]?.strings ?? []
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
            a.preview = t["preview"]?.bool ?? true
            a.press = t["press"]?.string
            a.role = t["role"]?.string
            a.mineOnly = t["mine_only"]?.bool ?? false
            a.htmlRun = t["html_run"]?.string
            a.needs = t["needs"]?.string
            if let v = t["path_scope"]?.string {
                guard let ps = Action.PathScope(rawValue: v) else { errors.append("action \(id): unknown path_scope '\(v)'"); continue }
                a.pathScope = ps
            }
            a.fileExtensions = (t["file_ext"]?.strings ?? []).map { $0.lowercased() }
            if let codes = t["ok_exit"]?.ints, !codes.isEmpty { a.okExit = codes.map { Int32($0) } }
            if let re = a.url, (try? NSRegularExpression(pattern: re)) == nil {
                errors.append("action \(id): bad url regex"); continue
            }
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
            if let re = a.url {
                guard let url = ctx.url, url.range(of: re, options: .regularExpression) != nil else { continue }
            }
            if let re = a.notURL, let url = ctx.url, url.range(of: re, options: .regularExpression) != nil { continue }
            if let n = a.needs {
                let has = ctx.capabilities.contains(n.hasPrefix("!") ? String(n.dropFirst()) : n)
                if n.hasPrefix("!") ? has : !has { continue }
            }
            if let re = a.press {
                guard ctx.nearbyButtons.contains(where: { $0.range(of: re, options: [.regularExpression, .caseInsensitive]) != nil }) else { continue }
            }
            var score = 0
            if !a.apps.isEmpty { score += 4 }
            if a.press != nil { score += 10 }   // the thing under the mouse wins
            if a.url != nil { score += 4 }
            switch a.input {
            case .entity:
                guard let kind = a.entity else { continue }
                for e in ctx.entities where e.kind == kind {
                    if kind == .path, let scope = a.pathScope {
                        switch scope {
                        case .local: if e.isUNC || !fileExists(e.target) { continue }
                        case .remote: if e.isUNC || fileExists(e.target) { continue }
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
            case .clipboard, .none:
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

    /// Multi-token fuzzy match over title + keywords; empty query keeps everything in original order.
    public static func filter(_ items: [PaletteItem], query: String) -> [PaletteItem] {
        FuzzyMatch.filter(items, query: query) { $0.title + " " + $0.action.keywords.joined(separator: " ") }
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

/// Host aliases from ~/.ssh/config and the files it Includes (no wildcards), in file order.
/// Usage: `SSHHosts.list(configText: text, read: { path in try? String(contentsOfFile: path) })`
public enum SSHHosts {
    public static func list(configText: String, home: String = NSHomeDirectory(), read: (String) -> String?, depth: Int = 0) -> [String] {
        var out: [String] = []
        for raw in configText.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" }).map(String.init)
            guard parts.count >= 2 else { continue }
            switch parts[0].lowercased() {
            case "host":
                out += parts.dropFirst().filter { !$0.contains("*") && !$0.contains("?") && !$0.hasPrefix("!") }
            case "include" where depth < 3:
                for inc in parts.dropFirst() {
                    var path = inc.hasPrefix("~") ? home + inc.dropFirst() : inc
                    if !path.hasPrefix("/") { path = home + "/.ssh/" + path }
                    if let text = read(path) { out += list(configText: text, home: home, read: read, depth: depth + 1) }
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
