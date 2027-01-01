import Foundation
import Testing
@testable import LensCore

/// Cross-surface UI consistency guard: `docs/UI-SURFACES.md` is the registry of every Lens surface, and these tests
/// fail `make test` when the code and the registry drift, or when one surface gets a change its twins did not.
/// Usage: `make test`; a failure names the surface that drifted and the docs/UI-SURFACES.md section to update.
@Suite("UI consistency guard")
struct UIConsistencyGuardTests {
    // MARK: repo files (read relative to this file, so it works from any checkout or worktree)

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func read(_ path: String) -> String {
        (try? String(contentsOf: root.appending(path: path), encoding: .utf8)) ?? ""
    }

    static let doc = read("docs/UI-SURFACES.md")
    static let lensApp = read("Sources/Lens/App/LensApp.swift")
    static let appButton = read("Sources/Lens/UI/AppButton.swift")

    /// The `{ … }` body of the first `func name(` in `source` (brace-matched), or nil.
    static func body(of name: String, in source: String) -> String? {
        guard let start = source.range(of: "func \(name)("),
              let open = source[start.upperBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var i = open
        while i < source.endIndex {
            if source[i] == "{" { depth += 1 }
            if source[i] == "}" {
                depth -= 1
                if depth == 0 { return String(source[open...i]) }
            }
            i = source.index(after: i)
        }
        return nil
    }

    /// Backticked first-column values of the table rows between `<!-- guard:<tag>:begin -->` and `:end -->`.
    static func registry(_ tag: String) -> [String] {
        guard let a = doc.range(of: "<!-- guard:\(tag):begin -->"),
              let b = doc.range(of: "<!-- guard:\(tag):end -->", range: a.upperBound..<doc.endIndex) else { return [] }
        return doc[a.upperBound..<b.lowerBound].split(separator: "\n").compactMap { line in
            guard let m = line.firstMatch(of: /^\|\s*`([^`]+)`\s*\|/) else { return nil }
            return String(m.1)
        }
    }

    /// Fails unless every marker is in `text`, in this order (first occurrence of each).
    static func expectOrder(_ markers: [String], in text: String?, surface: String, section: String,
                            sourceLocation: SourceLocation = #_sourceLocation) {
        guard let text else {
            Issue.record("\(surface): anchor function not found. Renamed it? Update the guard and \(section).",
                         sourceLocation: sourceLocation)
            return
        }
        let found = markers.map { m in text.range(of: m).map { text.distance(from: text.startIndex, to: $0.lowerBound) } }
        let missing = zip(markers, found).filter { $0.1 == nil }.map(\.0)
        let positions = found.compactMap { $0 }
        #expect(missing.isEmpty && positions == positions.sorted(),
                """
                \(surface) drifted: expected \(markers.joined(separator: " → ")) \
                (missing: \(missing.isEmpty ? "none" : missing.joined(separator: ", "))). \
                Apply the engine change to this surface too, then check every row of \(section).
                """, sourceLocation: sourceLocation)
    }

    static let engineSection = "docs/UI-SURFACES.md §2.1 Writing / Grammar Engines"

    // MARK: 1. every built-in action is in the registry, and the registry has no stale ids

    @Test func everyBuiltInActionIsRegistered() {
        let ids = ActionConfig.load(user: nil).actions.map(\.id)
        let registered = Self.registry("actions")
        #expect(!registered.isEmpty, "docs/UI-SURFACES.md: the <!-- guard:actions:begin/end --> table is missing or empty")
        for id in ids where !registered.contains(id) {
            Issue.record("""
                New built-in action `\(id)` (DefaultActions.swift) is not in docs/UI-SURFACES.md §3 Action Registry. \
                Add a row naming every surface that shows it (palette, menu bar, orb menu).
                """)
        }
        for id in registered where !ids.contains(id) {
            Issue.record("docs/UI-SURFACES.md §3 lists `\(id)`, which is no longer in DefaultActions.swift: remove or rename the row.")
        }
    }

    /// The live checker is gone everywhere (2026-12-31): nothing watches text typed in another app, no underline, popup or drawer.
    @Test func theLiveCheckerIsGone() {
        let root = Self.root
        for gone in ["Sources/Lens/UI/ReviewDrawer.swift", "Sources/Lens/UI/IssuePopover.swift", "Sources/Lens/Core/WritingChecker.swift", "Sources/Lens/Core/PersonalDictionary.swift",
                     "Sources/LensCore/WritingRules.swift", "Sources/LensCore/ProtectedText.swift", "Sources/LensCore/DictionaryFile.swift", "Sources/LensCore/UnderlineLayout.swift"] {
            #expect(!FileManager.default.fileExists(atPath: root.appending(path: gone).path), "\(gone) is back")
        }
        let ids = Set(ActionConfig.load(user: nil).actions.map(\.id))
        #expect(!ids.contains("review-issues"), "the Review issues row is gone")
        let names = ["WritingChecker", "WritingRules", "ReviewDrawer", "IssuePopover", "UnderlinePanel", "PersonalDictionary", "writing-issues", "grammarBadge", "pauseChecking",
                     "resumeChecking", "fromDrawer", "handleDrawerTab", "dismissForSession", "applyBatchIssues", "addIssueWordToDictionary", "setTextNotifications"]
        for f in ["Sources/Lens/App/LensApp.swift", "Sources/Lens/App/LensApp+Recent.swift", "Sources/Lens/UI/AppButton.swift", "Sources/Lens/UI/GrammarBadge.swift", "Sources/Lens/UI/Palette.swift",
                  "Sources/Lens/Core/AXTracker.swift", "Sources/Lens/Support/Config.swift", "Sources/Lens/Support/Doctor.swift", "Sources/LensCore/DefaultActions.swift", "Sources/LensCore/LensKeys.swift"] {
            let text = Self.read(f)
            for n in names { #expect(!text.contains(n), "\(f) still has `\(n)`") }
        }
        // nothing watches typing: no text-change notifications, no typing timer, no hover / scroll monitors in the orb or the tracker
        let tracker = Self.read("Sources/Lens/Core/AXTracker.swift"), orb = Self.appButton
        for n in ["kAXValueChangedNotification", "kAXSelectedTextChangedNotification", "valueChanged", "selectionChanged"] { #expect(!tracker.contains(n), "AXTracker watches text: `\(n)`") }
        for n in ["typingTimer", "typingDebounce", "addGlobalMonitorForEvents", "scrollMonitor", "hoverMonitor", "kAXValueAttribute", "WritingIssue", "UnderlineLayout"] { #expect(!orb.contains(n), "the orb still has `\(n)`") }
        #expect(!KeyScope.allCases.map(\.rawValue).contains("review") && !KeyScope.allCases.map(\.rawValue).contains("here"), "no drawer-only key scope")
    }


    /// UI audit F16: the glossary names each concept once, and the surfaces use its words.
    @Test func glossaryNamesEachConceptOnce() {
        let terms = Self.registry("glossary")
        for t in ["set", "mark", "item", "folder", "server"] {
            #expect(terms.contains(t), "docs/UI-SURFACES.md §0 Glossary lost `\(t)`")
        }
        #expect(Self.doc.contains("app display name") && Self.doc.contains("AppContext.displayAppName"))
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        for (old, surface) in [("\"Pinned Directories\"", Self.lensApp), ("Directories & Paths\"", Self.lensApp),
                               ("\"Download File from Server…\"", Self.lensApp), ("\"Open Jira Ticket\"", Self.lensApp),
                               ("Text(\"Lens keeps\")", palette), ("Space Pick", palette),
                               ("\"circle\")", Self.body(of: "fileRow", in: palette) ?? "")] {
            #expect(!surface.contains(old), "UI audit F16 / F5: `\(old)` is back; use the glossary's word (docs/UI-SURFACES.md §0)")
        }
    }

    /// UI audit F11: nothing in the palette closes by itself; a started transfer closes it at once (no "Started…" panel).
    @Test func noTimedMessages() {
        let flash = Self.body(of: "flash", in: Self.lensApp) ?? ""
        #expect(!flash.isEmpty && !flash.contains("Task.sleep"), "LensApp.flash must leave a step that stays (⏎ Done), not a timer")
        let copyPath = Self.body(of: "copyAbsolutePath", in: Self.lensApp) ?? ""
        #expect(!copyPath.contains("Task.sleep"), "copyAbsolutePath: no timed message")
        let executor = Self.read("Sources/Lens/Core/Executor.swift")
        #expect(!(Self.body(of: "transfer", in: executor) ?? "Started").contains("Started"), "Executor.transfer: no Started… panel")
    }

    @Test func everyBuiltInActionHasItsOwnIcon() {
        guard let a = Self.doc.range(of: "<!-- guard:actions:begin -->"),
              let b = Self.doc.range(of: "<!-- guard:actions:end -->") else { Issue.record("§3 table missing"); return }
        var column: [String: String] = [:]
        for line in Self.doc[a.upperBound..<b.lowerBound].split(separator: "\n") {
            if let m = line.firstMatch(of: /^\|\s*`([^`]+)`\s*\|\s*`([^`]+)`\s*\|/) { column[String(m.1)] = String(m.2) }
        }
        for action in ActionConfig.load(user: nil).actions {
            #expect(action.icon != nil, "`\(action.id)` has no icon in DefaultActions.swift (UI audit F9): add `icon = \"…\"`")
            #expect(action.icon != "terminal", "`\(action.id)`: a Terminal glyph claims an app; pick a symbol for what the row does")
            #expect(column[action.id] == action.icon,
                    "docs/UI-SURFACES.md §3 Icon column for `\(action.id)` says \(column[action.id] ?? "nothing"), DefaultActions says \(action.icon ?? "nothing")")
        }
        // the fallback for user actions never claims a terminal either
        for output in [Action.Output.replace, .clipboard, .show, .none] {
            var x = Action(id: "x", title: "x", run: "true"); x.output = output
            #expect(x.symbol(for: nil) != "terminal")
        }
    }

    // MARK: 2. every UI file is in the registry, and the registry has no stale files

    @Test func everyUISurfaceFileIsRegistered() throws {
        let dir = Self.root.appending(path: "Sources/Lens/UI")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") }.map { "Sources/Lens/UI/\($0)" }
        let registered = Self.registry("surface-files")
        #expect(!files.isEmpty, "Sources/Lens/UI not found from \(Self.root.path)")
        #expect(registered.contains("Sources/Lens/App/LensApp.swift"), "docs/UI-SURFACES.md §1: LensApp.swift (menu bar, ⚙, palette keys) must be registered")
        for f in files where !registered.contains(f) {
            Issue.record("""
                New UI file `\(f)` is not in docs/UI-SURFACES.md §1 Surface Inventory. Add a row (window class, drag, \
                glass, keys, ⚙) and add it to every §2 parity row it takes part in.
                """)
        }
        for f in registered where !FileManager.default.fileExists(atPath: Self.root.appending(path: f).path) {
            Issue.record("docs/UI-SURFACES.md §1 lists `\(f)`, which does not exist: remove or rename the row.")
        }
    }

    // MARK: 3. One way into grammar: Grammar fast…, on every surface; Fix Writing… is gone

    @Test func paletteOffersNoFixWritingRowAndOneGrammarFastRow() {
        let actions = ActionConfig.load(user: nil).actions
        for (name, bundleID) in [("Palette · Email (Outlook)", "com.microsoft.Outlook"), ("Palette · Webex", ActionSettingsScope.webexID)] {
            var c = AppContext()
            c.bundleID = bundleID
            c.focusedEditable = true
            c.focusedRole = "AXTextArea"
            c.selectionReliable = true
            c.refreshEntities()
            let rows = ActionMatcher.items(actions, for: c).map(\.action.id)
            #expect(!rows.contains { $0.hasPrefix("fix-writing") }, "\(name): no Fix Writing… row")
            #expect(rows.filter { $0 == GrammarFast.actionID }.count == 1, "\(name): one Grammar fast… row")
            for gone in ["fix-grammar-email", "rewrite-email", "webex-fix-grammar", "webex-rewrite"] { #expect(!rows.contains(gone)) }
        }
    }

    @Test func fixWritingIsNamedNowhere() {
        for f in ["Sources/Lens/App/LensApp.swift", "Sources/Lens/UI/AppButton.swift", "Sources/Lens/UI/Palette.swift",
                  "Sources/LensCore/DefaultActions.swift", "Sources/LensCore/GrammarFast.swift", "Sources/LensCore/LensKeys.swift", "docs/UI-SURFACES.md", "README.md"] {
            let text = Self.read(f)
            #expect(!text.contains("Fix Writing…") && !text.contains("fixWriting") && !text.contains("fix-writing"), "\(f) still names Fix Writing…")
        }
        // the orb keeps ONE entry, named Grammar fast…
        #expect(Self.read("Sources/Lens/UI/AppButton.swift").contains("add(GrammarFast.title, #selector(ctxGrammarFast))"))
    }

    /// 2026-12-23: grammar never writes into another app. No Replace, no paste, no typing, no diff-accept, no Undo toast for a grammar result;
    /// the only key grammar may post is a ⌘C read, and only when Accessibility returned nothing.
    @Test func noGrammarActionWritesIntoAnotherApp() {
        let app = Self.lensApp
        let grammarFns = ["startGrammar", "openGrammarFast", "openGrammarEntry", "polishGrammar", "runGrammar", "copyGrammar", "handleGrammarFast"]
        let writers = ["TextIO.paste", "TextIO.type", "ContextCapture.select", "restoreSelection", "accept()", "Replace(", "AXUIElementSetAttributeValue", "CGEvent", "abortPasteToClipboard", "showAppliedToast"]
        for fn in grammarFns {
            let body = Self.body(of: fn, in: app) ?? ""
            #expect(!body.isEmpty, "LensApp.\(fn) not found: update the guard")
            for w in writers { #expect(!body.contains(w), "LensApp.\(fn) must not write into another app (`\(w)`)") }
        }
        for f in ["Sources/Lens/Core/GrammarAgent.swift", "Sources/Lens/Core/GrammarCapture.swift"] {
            let text = Self.read(f)
            for w in writers + ["TextIO.copy(selectAll: true", "NSPasteboard.general"] { #expect(!text.contains(w), "\(f) must not write into another app (`\(w)`)") }
        }
        #expect(Self.read("Sources/Lens/Core/GrammarCapture.swift").contains("TextIO.copy"), "the ⌘C read fallback is the one key grammar can post")
        // the rows: no replace output, no mine-only paste, no Outlook HTML paste, no ask step
        for a in ActionConfig.load(user: nil).actions where a.id == GrammarFast.actionID {
            #expect(a.output != .replace && !a.mineOnly && a.htmlRun == nil && a.ask == nil, "\(a.id) must not write into an app")
            #expect(a.run == GrammarFast.run, "\(a.id) opens the Grammar fast window")
        }
        // the surfaces that start grammar all go through the one row
        #expect(app.contains("button.onGrammarFast") && app.contains("startGrammar()"))
        for gone in ["Replace in Outlook", "Replace in Webex", "apple-fm-grammar", "onRunAppleFM", "onRunHaiku", "fix-grammar-email", "rewrite-email", "webex-rewrite"] {
            for f in ["Sources/Lens/App/LensApp.swift", "Sources/Lens/UI/AppButton.swift", "Sources/Lens/UI/Palette.swift", "Sources/Lens/Core/Executor.swift", "Sources/LensCore/DefaultActions.swift"] {
                #expect(!Self.read(f).contains(gone), "\(f) still has `\(gone)`")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: Self.root.appending(path: "Sources/Lens/Core/LocalAI.swift").path), "Apple FM (LocalAI) is gone")
        // every copy button is made from the result file
        let copy = Self.body(of: "copyGrammar", in: app) ?? ""
        #expect(copy.contains("GrammarResults.read") && copy.contains("Executor.outlookHTML(file:") && copy.contains("webexMarkdown"), "copy buttons are produced from the saved file")
    }

    /// 2026-12-31: Grammar fast is direct and stateless: one fresh `claude -p` per polish, text on stdin, no shell string, no files, no session.
    @Test func grammarPolishIsDirectAndStateless() {
        let agent = Self.read("Sources/Lens/Core/GrammarAgent.swift")
        let code = agent.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")   // comments may say what it does not do
        for bad in ["Runner.run", "/bin/sh", "\"-c\"", "trustFolder", ".claude.json", "settings.json", "\"req-", "ctx-", "grammar-agent", "CLAUDE.md", "warm", "--resume", "--session-id", "stream-json"] {
            #expect(!code.contains(bad), "GrammarAgent must stay direct and stateless: `\(bad)`")
        }
        #expect(agent.contains("GrammarDirect.arguments") && agent.contains("GrammarDirect.userMessage") && agent.contains("posix_spawn"))
        let app = Self.lensApp
        for bad in ["notLoadedWhileRunning", "grammarBusy", "grammarTask", "grammarJob"] { #expect(!app.contains(bad) && !Self.read("Sources/Lens/UI/Palette.swift").contains(bad), "`\(bad)` is gone") }
        #expect(!FileManager.default.fileExists(atPath: Self.root.appending(path: "Resources/grammar-agent").path), "the agent folder resources are gone")
        // the last result, Test Claude and Show Files are on every grammar surface
        for id in ["grammar.test", "grammar.files", "grammar.last"] {
            let quick = QuickCatalog.grammar(engine: .sonnet, copyButtons: [], hasHistory: false, showPrompt: false, showHistory: false, busy: false).map(\.id)
            #expect(quick.contains(id), "⌘K in the window lacks \(id)")
            #expect(QuickCatalog.toolsRow(kind: .grammar, title: "Grammar fast…").map(\.id).contains(id), "⌘K on Tools row 2 lacks \(id)")
        }
        let settings = Self.body(of: "buildGrammarSettings", in: app) ?? ""
        #expect(settings.contains("Test Claude") && settings.contains("Show Files") && settings.contains("GrammarAgent.lastLine()"), "Grammar ⚙ lacks the last result, Test Claude or Show Files")
        #expect(QuickCatalog.grammar(engine: .sonnet, copyButtons: [], hasHistory: false, showPrompt: false, showHistory: false, busy: true, canRetry: true).map(\.id).contains("grammar.retry") ||
                QuickCatalog.grammar(engine: .sonnet, copyButtons: [], hasHistory: false, showPrompt: false, showHistory: false, busy: false, canRetry: true).map(\.id).contains("grammar.retry"), "⌘K has Retry")
        #expect(Self.read("Sources/Lens/UI/Palette.swift").contains("retryGrammar") && Self.read("Sources/Lens/UI/Palette.swift").contains("cancelGrammar"), "the window has Retry and Cancel buttons")
        let doctor = Self.read("Sources/LensCore/DoctorReport.swift")
        #expect(doctor.contains("no session: each polish starts its own Claude") && !doctor.contains("mdgen + rex"), "Lens doctor: last result and no-session line")
    }

    /// File Sets (Tools row 4) is the one door: no app has a set row of its own, and its list opens, drags and uploads sets.
    @Test func fileSetsIsTheOneDoor() {
        let section = "docs/UI-SURFACES.md §2.6"
        for a in ActionConfig.load(user: nil).actions {
            #expect(!a.run.hasPrefix("lens:file-set") && !a.run.hasPrefix("lens:mark-files"), "\(a.id) is a second door to file sets: \(section)")
        }
        #expect(ToolRows.rows[3].id == ToolRows.fileSetsID, "File Sets is row 4 in every app: \(section)")
        #expect(Self.lensApp.contains("run == ToolRows.fileSetsRun { openMarking()") && Self.lensApp.contains("func loadFinderFolder"), "File Sets lists the front app's files: \(section)")
        #expect(Self.read("Sources/Lens/UI/Palette.swift").contains("setRowDrag("), "a set row drags out as all its files: \(section)")
    }

    @Test func noSurfaceMentionsHarper() {
        for (surface, code) in [("LensApp.swift", Self.lensApp), ("AppButton.swift", Self.appButton)] {
            #expect(!code.localizedCaseInsensitiveContains("harper"), "\(surface) still mentions Harper, which Lens no longer has")
        }
    }

    /// Menu teardown (2026-12-21): the menu bar is health rows, Open Lens, Screenshot, activity rows, View Logs…, Quit
    /// (2026-12-22: no row opens a config file, no file-path subtitles). No Preferences ▸, no Reload row, no front-app rows; docs/UI-SURFACES.md §1 lists every removed row.
    @Test func topMenuBarStaysMinimalAndCohesive() {
        let pop = Self.body(of: "populate", in: Self.lensApp) ?? ""
        for gone in ["addFrontApp(", "addLastEdit(", "addSubmenus(", "Preferences", "Reload", "Activity…\"", "Edit Grammar Prompt", "addFileRow(", "subtitle"] {
            #expect(!pop.contains(gone), "Top macOS menu bar must NOT have `\(gone)` (docs/UI-SURFACES.md §1 Menu bar teardown)")
        }
        Self.expectOrder(["addHealth(", "addOpenLens(", "addScreenshot(", "addActivity(", "View Logs…", "Quit Lens"],
                         in: pop, surface: "Top menu bar (LensApp.populate)", section: "docs/UI-SURFACES.md §1 Menu bar teardown")
        for gone in ["func addSubmenus", "func buildWritingAI", "func buildSettingsFiles", "func buildDirectories", "func buildRecentHistory", "func buildFileSets",
                     "private enum FrontKind", "func addFrontApp", "func menuReload", "Reload Settings", "Open Settings…", "Edit Settings…", "func menuEdit("] {
            #expect(!Self.lensApp.contains(gone), "LensApp.swift still has `\(gone)`: the menu teardown removed it")
        }
        for row in ["Preferences", "Reload Settings", "Floating Orb", "Folders & Paths", "Recent History", "Writing & AI", "Settings & Files"] {
            #expect(Self.doc.contains(row), "docs/UI-SURFACES.md must list the removed menu row `\(row)`")
        }
        #expect(Self.lensApp.contains("SettingsWatcher(") && Self.read("Sources/Lens/Support/SettingsWatcher.swift").contains("settings reloaded"), "settings reload on their own (no Reload row)")
    }

    /// 2026-12-22: no settings file in the UI. Lens never opens, creates or points at settings.toml; ⌘, is not a key.
    @Test func noSettingsFileInTheUI() {
        let fm = FileManager.default
        let src = Self.root.appending(path: "Sources")
        var offenders: [String] = []
        for case let u as URL in fm.enumerator(at: src, includingPropertiesForKeys: nil)! where u.pathExtension == "swift" {
            let text = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
            for bad in ["Edit Settings", "ensureFile", "case openSettings", "onOpenSettingsFile", "jira_url", "LENS_JIRA_URL", "\"jira-open\"", "edit ~/external/lens/settings.toml"]
            where text.contains(bad) { offenders.append("\(u.lastPathComponent): \(bad)") }
        }
        #expect(offenders.isEmpty, "settings.toml feature is gone: \(offenders)")
        #expect(!Self.doc.contains("| `Edit Settings…`") && !Self.doc.contains("⌘, openSettings"), "docs/UI-SURFACES.md still lists Edit Settings…")
    }

    @Test func doctorHasNoAppleAIAndNamesGrammar() {
        let doctor = Self.read("Sources/LensCore/DoctorReport.swift")
        #expect(!doctor.contains("Apple AI") && !doctor.contains("benchmark"), "Lens doctor: Apple FM is gone")
        #expect(doctor.contains("\"Grammar fast\"") && doctor.contains("\"Grammar results\""), "Lens doctor names Grammar fast and where results are kept")
    }

    @Test func directRunIDsAreRealActions() {
        // menu bar / orb / drawer shortcuts run default actions by id: a renamed action must not silently break them
        let ids = Set(ActionConfig.load(user: nil).actions.map(\.id)).union(SSHRows.ids)   // the SSH tab's rows are runnable by id too
        let lists = Self.lensApp.matches(of: /ids:\s*\[([^\]]*)\]/).map { String($0.1) }
        #expect(!lists.isEmpty, "LensApp.swift: no runActionDirectly(ids:) calls found; update the guard")
        for list in lists {
            for m in list.matches(of: /"([^"]+)"/) where !ids.contains(String(m.1)) {
                Issue.record("LensApp.swift runs action id `\(m.1)` that DefaultActions.swift no longer has. See docs/UI-SURFACES.md §3.")
            }
        }
    }

    // MARK: 4. every interactive panel routes keys through NavigationKey

    @Test func interactivePanelsUseNavigationKey() {
        let panels: [(String, String?)] = [
            ("Actions Palette (LensApp.handle)", Self.body(of: "handle", in: Self.lensApp)),
            ("Activity Panel (ActivityPanel.swift)", Self.read("Sources/Lens/UI/ActivityPanel.swift")),
            ("Diff Toast (ChangeToast.swift)", Self.read("Sources/Lens/UI/ChangeToast.swift")),
        ]
        for (surface, code) in panels {
            guard let code, !code.isEmpty else {
                Issue.record("\(surface): key handler not found; update the guard and docs/UI-SURFACES.md §2.3")
                continue
            }
            #expect(code.contains("NavigationKey.classify("),
                    "\(surface) no longer routes keys through NavigationKey.classify: see docs/UI-SURFACES.md §2.3 Navigation & Keyboard")
            // arrows / Return / Esc are NavigationKey's job: no ad-hoc arrow key codes (123–126)
            #expect(code.firstMatch(of: /keyCode\s*==\s*12[3-6]\b|case\s+12[3-6]\b/) == nil,
                    "\(surface) matches raw arrow key codes; use NavigationKey (docs/UI-SURFACES.md §2.3)")
        }
    }

    // MARK: 4b. one Esc rule: the footer word comes from the stack, Esc goes through escapeBack (UI audit F2 / F3)

    @Test func escapeFollowsOneRule() {
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        #expect(palette.contains("model.escapeWord"), "Palette footer must say Esc Back / Esc Close from PaletteModel.escapeWord: docs/UI-SURFACES.md §2.3")
        // only the message and Saved steps (nothing behind them) may hard-code "Esc Close"
        #expect(palette.components(separatedBy: "Esc Close").count - 1 <= 2,
                "Palette.swift hard-codes \"Esc Close\" on a step that can have one behind it: use model.escapeWord (docs/UI-SURFACES.md §2.3)")
        let handle = Self.body(of: "handle", in: Self.lensApp) ?? ""
        #expect(handle.contains("escapeBack()"), "LensApp.handle must route Esc through escapeBack (the one Esc rule, docs/UI-SURFACES.md §2.3)")
        #expect(Self.doc.contains("The one Esc rule"), "docs/UI-SURFACES.md §2.3 lost the one Esc rule")
    }

    // MARK: 4c. one file set menu in the palette and the window, and no "current" set anywhere (UI audit F6 / F7)

    @Test func fileSetMenusShareOneBuilder() {
        let palette = Self.body(of: "fileSetMenu", in: Self.lensApp) ?? ""
        let window = Self.body(of: "menuNeedsUpdate", in: Self.read("Sources/Lens/UI/FileSetWindow.swift")) ?? ""
        for (surface, code) in [("Palette (LensApp.fileSetMenu)", palette), ("File Sets window (menuNeedsUpdate)", window)] {
            #expect(code.contains("FileSetActions.menu("), "\(surface) must build its right-click menu with FileSetActions.menu (FileSetMenu): docs/UI-SURFACES.md §2.6")
            #expect(!code.contains("ClosureMenuItem("), "\(surface) adds its own menu rows: put them in FileSetMenu so both surfaces get them")
        }
        for (file, code) in [("PickSources.swift", Self.read("Sources/Lens/Core/PickSources.swift")),
                             ("FileSetWindow.swift", Self.read("Sources/Lens/UI/FileSetWindow.swift")),
                             ("main.swift", Self.read("Sources/Lens/main.swift"))] {
            #expect(!code.contains("current\""), "\(file) still shows a “current” set (removed: sets are ordered by last use)")
            #expect(!code.contains("library.current?.name ?"), "\(file) still marks the current set")
        }
        #expect(!(Self.body(of: "buildFileSets", in: Self.lensApp) ?? "").contains("checked:"), "menu bar File Sets ▸ still ticks a “current” set")
    }

    // MARK: 4c'. ⌫ in a set is the same verb on every surface: remove from the set, ⌘Z from one undo store (UI audit F5)

    @Test func backspaceRemovesFromASetEverywhere() {
        let handle = Self.body(of: "handleFileSet", in: Self.lensApp) ?? ""
        #expect(handle.contains("removeFromSetInPalette("), "⌫ in the palette's set view must remove from the set, as the File Sets window does (docs/UI-SURFACES.md §2.3)")
        #expect(handle.contains("undoLast()"), "⌘Z in the palette's set view must use FileSetLibrary.undoLast, the window's undo store")
        #expect(!handle.contains("stepBack()"), "the palette's set view goes back with Esc only (escapeBack), never ⌫ (UI audit F5)")
        let window = Self.read("Sources/Lens/UI/FileSetWindow.swift")
        #expect(window.contains("library.undoLast()") && !window.contains("var lastRemoved"),
                "File Sets window must undo through FileSetLibrary.undoLast (one store with the palette), not its own copy")
        #expect(Self.read("Sources/Lens/UI/Palette.swift").contains("⌫ Remove   ⌘Z Undo"), "the set view's footer must show ⌫ Remove   ⌘Z Undo")
    }

    // MARK: 4c''. marks are kept per folder for the session, saving clears them (UI audit F2)

    @Test func marksAreKeptPerFolder() {
        #expect((Self.body(of: "openMarking", in: Self.lensApp) ?? "").contains("keptMarks.restore("), "File Sets must restore the folder's kept marks (docs/UI-SURFACES.md §2.3, UI audit F2)")
        #expect((Self.body(of: "commitMarks", in: Self.lensApp) ?? "").contains("keptMarks.clear("), "saving marks to a set must clear the folder's kept marks")
        #expect(Self.read("Sources/Lens/UI/Palette.swift").contains("kept from before"), "the marking line must say the marks were kept from before")
    }

    // MARK: 4d. footers name the verb, headers are breadcrumbs after the list (UI audit F8)

    @Test func footersNameTheVerb() {
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        for banned in ["⏎ Run", "⏎ Choose", "↑↓ Choose"] {
            #expect(!palette.contains(banned), "Palette footer says `\(banned)`: name what ⏎ does (PaletteModel.acceptVerb, docs/UI-SURFACES.md §2.3)")
        }
        #expect(palette.contains("model.breadcrumb"), "Palette header must show PaletteModel.breadcrumb after the list step (docs/UI-SURFACES.md §2.3)")
    }

    // MARK: 4e. SSH to server…: a row of the SSH tab (any app), keys through NavigationKey, the password never logged

    @Test func sshToServerIsAnSSHTabRow() {
        guard let a = SSHRows.actions.first(where: { $0.id == "terminal-ssh-space" }) else {
            Issue.record("SSH to server… (terminal-ssh-space) is gone from SSHRows.swift: docs/UI-SURFACES.md §2.2"); return
        }
        #expect(a.apps.isEmpty && a.needs == nil, "SSH to server… is listed in the SSH tab from any app")
        #expect(!ActionConfig.load(user: nil).actions.contains { $0.id == a.id }, "SSH rows never go back into Here (DefaultActions.swift)")
        let keys = Self.body(of: "handleSSHForm", in: Self.lensApp) ?? ""
        #expect(keys.contains("NavigationKey.classify(") && keys.contains("escapeBack()"),
                "LensApp.handleSSHForm must classify keys with NavigationKey and go back through escapeBack (docs/UI-SURFACES.md §2.3)")
        #expect(keys.firstMatch(of: /keyCode\s*==\s*12[3-6]\b/) == nil, "handleSSHForm matches raw arrow key codes")
        let connect = Self.body(of: "connectSSH", in: Self.lensApp) ?? ""
        #expect(connect.contains("password: (given)") && !connect.contains("\\(model.ssh.password"),
                "connectSSH may say `password: (given)`, never the password")
        #expect(connect.contains("HandoffStore.zero("), "connectSSH zeroes its copy of the password")
        #expect(Self.doc.contains("`.sshForm`") && Self.doc.contains("Lens ssh-space"), "docs/UI-SURFACES.md lost SSH to server…")
    }

    // MARK: 4e2. SSH to server…'s Then run / [run] / [ssh]: the form box, the CLI, doctor, README, template, registry

    @Test func sshRunAndFlagsStayInStepOnEverySurface() {
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        let spaces = Self.read("Sources/Lens/Core/SSHSpaces.swift")
        #expect(palette.contains("sshBox(\"Then run\", hint: \"typed after login · | = per pane\""),
                "the form lost its Then run box (docs/UI-SURFACES.md §2.2 SSH to server)")
        #expect(palette.contains("case host, panes, run, usePassword, password"), "Then run sits after Panes; the checkbox between Then run and Password")
        #expect((Self.body(of: "handleSSHForm", in: Self.lensApp) ?? "").contains("[.host, .panes, .run] + (model.sshToggleShown ? [.usePassword] : [])"), "Tab must reach Then run and the checkbox")
        let connectBody = Self.body(of: "connectSSH", in: Self.lensApp) ?? ""
        #expect(connectBody.contains("isPAM(host) || model.sshUsePassword") && connectBody.contains("PasswordPaste.clean("), "connectSSH honours the checkbox and strips one line break")
        #expect(spaces.contains("\"--password\"") && Self.read("Sources/Lens/main.swift").contains("[--password]"), "Lens ssh-space --password is the CLI twin of the checkbox")
        #expect(!connectBody.contains("\\(model.ssh.password") && !connectBody.contains("SSHPASS"), "the password is never logged")
        #expect(Self.doc.contains("Log in with a password") && Self.doc.contains("--password"), "docs/UI-SURFACES.md lost the checkbox / --password")
        let connect = Self.body(of: "connectSSH", in: Self.lensApp) ?? ""
        #expect(connect.contains("SSHRun.commands(") && connect.contains("recordSSHRun("), "connectSSH must split Then run per pane and remember it")
        #expect((Self.body(of: "openSSHForm", in: Self.lensApp) ?? "").contains("sshRefreshRun()"), "the form opens with Then run prefilled")
        let open = Self.body(of: "open", in: spaces) ?? ""
        for piece in ["split -s ", "send -s ", "send-key -s "] {
            #expect(open.contains(piece), "SSHSpaces.open must pass `-s <session>` with `-b` (`\(piece)`)")
        }
        let wait = Self.body(of: "typeOne", in: spaces) ?? ""
        for piece in ["RexCLI.capture", "Rex.promptShows", "foregroundIsSSH", "send -s \\(s) -b \\(b)", "send-key -s \\(s) -b \\(b)"] {
            #expect(wait.contains(piece), "SSHSpaces.typeOne lost `\(piece)` (docs/UI-SURFACES.md §2.2)")
        }
        let rexCLI = Self.read("Sources/Lens/Core/RexCLI.swift")
        #expect(rexCLI.contains("block call -s ") && rexCLI.contains("capture -s "),
                "RexCLI must pass `-s <session>` alongside `-b <block>` so Rex searches the target session")
        for (name, src) in [("SSHSpaces.swift", spaces), ("RexCLI.swift", rexCLI)] {
            #expect(src.firstMatch(of: /\b(?:split|send|send-key|capture|block call)\s+-b\b/) == nil,
                    "\(name) passes `-b` without `-s`: Rex only searches the caller's session unless `-s` is given")
        }
        #expect((Self.body(of: "cliSpace", in: spaces) ?? "").contains("--run"), "Lens ssh-space lost --run (the form's twin)")
        let cliSSH = Self.body(of: "cliSSH", in: spaces) ?? ""
        #expect(cliSSH.contains("sshFlags(for:") && cliSSH.contains("flags: flags"), "Lens ssh must pass the [ssh] flags")
        #expect(!(Self.body(of: "cliPamRun", in: spaces) ?? "").contains("sshFlags"), "transfers keep ~/.ssh/config: no [ssh] flags there")
        let doctor = Self.read("Sources/LensCore/DoctorReport.swift")
        #expect(doctor.contains("[run] rule(s)") && doctor.contains("[ssh] rule(s)") && doctor.contains("(this line is not used)"),
                "Lens doctor must count [run] / [ssh] and list refused [ssh] lines")
        for (name, text) in [("README.md", Self.read("README.md")), ("SSHServersINI.template", SSHServersINI.template), ("docs/UI-SURFACES.md", Self.doc)] {
            #expect(text.contains("[run]") && text.contains("[ssh]"), "\(name) must document ssh.ini [run] and [ssh]")
        }
        #expect(Self.doc.contains("Then run") && Self.doc.contains("Didn't see a prompt on HOST: nothing typed"), "docs/UI-SURFACES.md lost Then run")
    }

    // MARK: 4f. SCP lines: the terminal / Finder rows, one name on every surface, keys through NavigationKey

    @Test func scpLinesStayInStepOnEverySurface() {
        let actions = SSHRows.actions
        for (id, dir) in [("terminal-scp-up", SCPDirection.upload), ("terminal-scp-down", .download)] {
            guard let a = actions.first(where: { $0.id == id }) else { Issue.record("\(id) is gone: docs/UI-SURFACES.md §2.2"); continue }
            #expect(a.title == dir.title, "\(id) must be called “\(dir.title)” (docs/UI-SURFACES.md §2.2)")
            #expect(a.keywords.contains("scp") && a.keywords.contains(dir == .upload ? "upload" : "download"), "\(id) keeps its old keywords plus scp")
        }
        #expect(actions.allSatisfy { $0.apps.isEmpty }, "the SSH tab lists SCP in every app")
        let keys = Self.body(of: "handleSCPLine", in: Self.lensApp) ?? ""
        #expect(keys.contains("NavigationKey.classify(") && keys.contains("escapeBack()"),
                "LensApp.handleSCPLine must classify keys with NavigationKey and go back through escapeBack (docs/UI-SURFACES.md §2.3)")
        #expect(keys.firstMatch(of: /keyCode\s*==\s*12[3-6]\b/) == nil, "handleSCPLine matches raw arrow key codes")
        #expect(Self.read("Sources/LensCore/DoctorReport.swift").contains("\"SCP lines\""), "Lens doctor lost its SCP lines line")
        for old in ["Upload files to server…", "Download files from server…", "Upload selected files to server…"] {
            for doc in ["README.md", "docs/SHOWCASE.md", "docs/UI-SURFACES.md"] {
                #expect(!Self.read(doc).contains(old), "\(doc) still names `\(old)`: the row is “SCP local → remote” / “SCP remote → local”")
            }
        }
        #expect(Self.doc.contains("`.scpLine`") && Self.doc.contains("handleSCPLine"), "docs/UI-SURFACES.md lost the SCP line")
    }

    // MARK: 5. movable panels drag from their header on macOS 27 and by background

    @Test func movablePanelsDrag() {
        for file in ["Sources/Lens/UI/ActivityPanel.swift", "Sources/Lens/UI/Palette.swift"] {
            let code = Self.read(file)
            #expect(code.contains(".windowDragArea()"),
                    "\(file) lost .windowDragArea() (header WindowDragGesture): see docs/UI-SURFACES.md §2.5 Visual invariants")
            #expect(code.contains("isMovableByWindowBackground = true"),
                    "\(file) lost isMovableByWindowBackground = true: see docs/UI-SURFACES.md §2.5 Visual invariants")
        }
    }

    // MARK: 6. folder menus stay actionable in the menu bar and the ⚙ menu; empty Clear/Reset rows hide

    @Test func folderMenusStayActionable() {
        let mgmt = Self.body(of: "addFolderManagement", in: Self.lensApp) ?? ""
        for title in ["Pin Local Folder…", "Pin Server Folder…"] {
            #expect(mgmt.contains("\"\(title)\""), "LensApp.addFolderManagement lost `\(title)`: see docs/UI-SURFACES.md §2.2 SCP / Folders")
        }
        #expect(mgmt.contains("addServersINI("))
        // the menu bar's Folders & Paths ▸ is gone: pinning, servers, ssh config, sets and clearing live in the Terminal / Finder ⚙ (UI teardown 2026-12-21)
        let gear = Self.body(of: "buildFolderSettings", in: Self.lensApp) ?? ""
        for call in ["addFolderManagement(", "menuSSHConfig", "addFileSetsShortcut(", "addClearDirectories("] {
            #expect(gear.contains(call), "Header ⚙ .scp (LensApp.buildFolderSettings) lost \(call): docs/UI-SURFACES.md §2.2")
        }
        #expect((Self.body(of: "buildWritingSettings", in: Self.lensApp) ?? "").contains("addFileSetsShortcut("),
                "Header ⚙ .writing in email offers File Sets (UI audit F13)")
        // ssh.ini (Edit Servers & Folders…) is in every app's header ⚙ (owner, 2026-12-11)
        #expect((Self.body(of: "buildWritingSettings", in: Self.lensApp) ?? "").contains("addServersINI("),
                "Header ⚙ .writing lost Edit Servers & Folders…: docs/UI-SURFACES.md")
        #expect((Self.body(of: "showActionSettingsMenu", in: Self.lensApp) ?? "").contains("case .general: addServersINI(to: m)"),
                "Header ⚙ .general lost Edit Servers & Folders…: docs/UI-SURFACES.md")
        // one name for ssh.ini everywhere
        #expect((Self.body(of: "addServersINI", in: Self.lensApp) ?? "").contains("\"Edit Servers & Folders…\""))
        for old in ["Edit Servers & Common Paths", "(ssh.ini, ~/.ssh/config)…"] {
            #expect(!Self.lensApp.contains(old) && !Self.read("Sources/Lens/Core/PickSources.swift").contains(old),
                    "ssh.ini has one name, “Edit Servers & Folders…” (UI audit F13): `\(old)` is back")
        }
        for fn in ["addClearDirectories"] {
            #expect((Self.body(of: fn, in: Self.lensApp) ?? "").contains("guard "),
                    "LensApp.\(fn) must hide itself when there is nothing to clear (no greyed-out rows): docs/UI-SURFACES.md §2.4")
        }
    }

    // MARK: 7. every screenshot the showcase links exists

    /// UI audit F18: every action SHOWCASE's feature matrix names is a real built-in title (palette words, `{…}` = the entity).
    @Test func showcaseActionTitlesExist() {
        let showcase = Self.read("docs/SHOWCASE.md")
        guard let a = showcase.range(of: "## Complete Feature Matrix"),
              let b = showcase.range(of: "\n---", range: a.upperBound..<showcase.endIndex) else {
            Issue.record("docs/SHOWCASE.md: the Complete Feature Matrix is gone"); return
        }
        func norm(_ s: String) -> String {
            s.replacingOccurrences(of: "`", with: "").replacing(/\{[a-z]+\}/, with: "{entity}")
        }
        let titles = Set((ActionConfig.load(user: nil).actions + SSHRows.actions).map { norm($0.title) })
        var named = 0
        for line in showcase[a.upperBound..<b.lowerBound].split(separator: "\n") where line.hasPrefix("| **") {
            let cols = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard cols.count > 3 else { continue }
            for part in cols[3].components(separatedBy: " · ") {
                guard let m = part.firstMatch(of: /^\*\*([^*]+)\*\*/) else { continue }
                named += 1
                #expect(titles.contains(norm(String(m.1))),
                        "docs/SHOWCASE.md feature matrix names “\(m.1)”, which no built-in action is called (DefaultActions.swift titles)")
            }
        }
        #expect(named >= 10, "the guard found only \(named) action names in SHOWCASE's matrix: did its layout change?")
    }

    @Test func showcaseImagesExist() {
        let showcase = Self.read("docs/SHOWCASE.md")
        let images = Set(showcase.matches(of: /images\/[A-Za-z0-9_.-]+\.png/).map { String($0.0) })
        #expect(!images.isEmpty, "docs/SHOWCASE.md links no images/*.png (moved?)")
        for img in images.sorted() where !FileManager.default.fileExists(atPath: Self.root.appending(path: "docs/\(img)").path) {
            Issue.record("docs/SHOWCASE.md links \(img), which is missing under docs/: re-shoot it in lens-test or fix the link")
        }
    }

    // MARK: 8. rule, skill and CLAUDE.md pointers are in place

    @Test func guardRuleAndSkillExist() {
        for path in [".agents/rules/ui-surface-parity.md", ".agents/skills/ui-parity-check/SKILL.md"] {
            let text = Self.read(path)
            #expect(!text.isEmpty, "\(path) is missing or empty")
            #expect(text.contains("docs/UI-SURFACES.md"), "\(path) must point to docs/UI-SURFACES.md")
        }
        let claude = Self.read("CLAUDE.md")
        #expect(claude.contains("docs/UI-SURFACES.md") && claude.contains("UIConsistencyGuardTests"),
                "CLAUDE.md must point agents to docs/UI-SURFACES.md and UIConsistencyGuardTests")
    }

    // MARK: the registry names every anchor the guard checks

    @Test func registryNamesEveryGuardedAnchor() {
        for anchor in ["populate", "buildWritingSettings", "buildContextMenu",
                       "formatText", "addFolderManagement", "buildFolderSettings", "buildGrammarSettings", "NavigationKey",
                       "windowDragArea", "UIConsistencyGuardTests", "handleSCPLine", "SettingsWatcher", "LogWindow"] {
            #expect(Self.doc.contains(anchor), "docs/UI-SURFACES.md no longer mentions `\(anchor)`, which UIConsistencyGuardTests checks")
        }
    }

    /// Bansho merge Phase 1: the pill strip, the hotkeys and the Tools rows reach every surface of docs/UI-SURFACES.md §2.7.
    private enum Body { static func has(_ s: String, in b: String?) -> Bool { b?.contains(s) ?? false } }

    /// Bansho merge Phase 5: one key table, the sheet, Edit keys without per-box patches, on every surface.
    @Test func keysStayInStep() {
        let section = "docs/UI-SURFACES.md §2.8 Keys"
        let app = Self.lensApp
        #expect(app.contains("hiddenMainMenu()") && app.contains("NSApp.mainMenu ="), "the hidden Edit menu is gone: \(section)")
        for patch in ["NSText.paste(_:)), to: nil, from: nil); return true", "{ selectAllInField(); return true }"] {
            #expect(!app.contains(patch) && !Self.read("Sources/Lens/App/LensApp+Tools.swift").contains(patch), "a per-box ⌘V / ⌘A patch came back (`\(patch)`): \(section)")
        }
        let handle = Self.body(of: "handle", in: app)
        #expect(Body.has(".closeNow", in: handle) && Body.has(".showKeys", in: handle) && Body.has(".deleteWordBack", in: handle), "LensApp.handle lost ⌘W / ⌘/ / ⌃W: \(section)")
        #expect(Body.has("allowBareDigits: true", in: handle), "bare 1–9 are gone from Here / pick lists: \(section)")
        // every surface that lists the sheet
        #expect(Self.body(of: "showActionSettingsMenu", in: app)?.contains("Keyboard Shortcuts…") == true, "header ⚙ lost Keyboard Shortcuts…: \(section)")
        #expect(Self.appButton.contains("Keyboard Shortcuts…") && Self.appButton.contains("onShowKeys"), "orb menu lost Keyboard Shortcuts…: \(section)")
        #expect(Self.read("Sources/Lens/main.swift").contains("case \"keys\""), "`Lens keys` is gone: \(section)")
        let doctor = Self.read("Sources/Lens/Support/Doctor.swift")
        #expect(doctor.contains("SystemShortcuts.clashes") && doctor.contains("keyCount"), "`Lens doctor` lost the key checks: \(section)")
        #expect(HotkeySlot.allCases.contains(.keys) && HotkeySlot.keys.defaultSpec == "hyper+/", "Hyper+/ is not the default key sheet key: \(section)")
        for needle in ["KeySheet.swift", "LensKeys", "Keyboard Shortcuts…", "SystemShortcuts", "keys.sh", "recv->shown", "hiddenMainMenu"] {
            #expect(Self.doc.contains(needle), "docs/UI-SURFACES.md lost `\(needle)`: \(section)")
        }
        // every key the sheet lists for the Recent scope has a handler case
        for k in ["case .copyFile", "case .open", "case .reveal", "case .rename", "case .forget"] {
            #expect(Self.read("Sources/Lens/App/LensApp+Recent.swift").contains(k), "no handler for `\(k)`: \(section)")
        }
    }

    @Test func pillsHotkeysAndForwardedRowsStayInStep() {
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        let section = "docs/UI-SURFACES.md §2.7 Pills, Tools rows and global hotkeys"
        Self.expectOrder(["Tools", "Recent Files", "Recent Screenshots"], in: Pill.allCases.map(\.title).joined(separator: " | "), surface: "Tab order", section: section)
        #expect(palette.contains("pillStrip") && palette.contains("Tab Next tab"), "Palette header / footer lost the tab strip: \(section)")
        #expect(Self.lensApp.contains("PillKeys.move") && Self.lensApp.contains("hotkeyPressed"), "palette keys / hotkeys: \(section)")
        Self.expectOrder(["addOpenLens(to: m)", "addScreenshot(to: m)"], in: Self.lensApp, surface: "Menu bar group B", section: section)
        #expect(Body.has("Is Used by Another App", in: Self.body(of: "addHealth", in: Self.lensApp)), "menu bar health group lost the per-key hotkey rows: \(section)")
        #expect(Body.has("Allow Permissions…", in: Self.body(of: "addHealth", in: Self.lensApp)) && !(Self.body(of: "addHealth", in: Self.lensApp) ?? "").contains("missing.count"), "menu bar health group: one `Allow Permissions…` row, required permissions only: \(section)")
        #expect(!Self.read("Sources/Lens/Support/Doctor.swift").contains("Bansho"), "`Lens doctor` must not ask Bansho anything: \(section)")
        #expect(DoctorReport.formatText(DoctorReport(accessibility: true, mdgenPath: nil, rexPath: nil,
                                                      settings: .init(exists: false, actionCount: 0),
                                                      ssh: .init(iniExists: false, iniHosts: 0, iniFolders: 0, sshConfigHosts: 0), hotkey: "x")).contains("Hotkeys"))
        for needle in ["pillStrip", "ToolRows", "Hyper+X", "[hotkeys]"] {
            #expect(Self.doc.contains(needle), "docs/UI-SURFACES.md lost `\(needle)`: \(section)")
        }
        // none of them leaked into the built-in actions
        let builtIn = Set(ActionConfig.load(user: nil).actions.map(\.id))
        for r in ToolRows.rows where r.id != GrammarFast.actionID { #expect(!builtIn.contains(r.id), "`\(r.id)` must stay a Tools row, not a Here action") }
    }

    /// Bansho merge Phase 3a: the Recent pill (native list, keys, row menu, context ⏎, watcher, doctor line) on every surface.
    @Test func recentPillStaysInStep() {
        let section = "docs/UI-SURFACES.md §2.7 Pills (Recent pill)"
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        let recentApp = Self.read("Sources/Lens/App/LensApp+Recent.swift")
        #expect(palette.contains("showsRecentList") && palette.contains("RecentListView") && palette.contains("recentFooter"), "Palette lost the Recent list / footer: \(section)")
        #expect(Self.lensApp.contains("handleRecent(k)") && Self.lensApp.contains("RecentService.shared.start") && Self.lensApp.contains("RecentService.shared.stop()"),
                "LensApp must route keys to handleRecent and start / stop the watcher: \(section)")
        #expect(Self.read("Sources/Lens/Support/Doctor.swift").contains("recentStatus"), "`Lens doctor` lost the Recent Files line: \(section)")
        #expect(DoctorReport.formatText({
            var r = DoctorReport(accessibility: true, mdgenPath: nil, rexPath: nil,
                                 settings: .init(exists: false, actionCount: 0),
                                 ssh: .init(iniExists: false, iniHosts: 0, iniFolders: 0, sshConfigHosts: 0), hotkey: "x")
            r.recent = RecentStatus(storePath: "~/r.json", storeExists: true, entries: 3, ownIgnoreRules: 0, days: 14)
            return r
        }()).contains("Recent Files"), "Doctor text lost the Recent Files line: \(section)")
        // every row-menu command is wired, and its key shows in the docs
        for c in RecentCommand.allCases { #expect(recentApp.contains(".\(c.rawValue)"), "LensApp+Recent.swift does not run `\(c.rawValue)`: \(section)") }
        for needle in ["Recent Files", "RecentListView", "RecentKey", "RecentEnter", "RecentCommand", "recent.json", "[recent]",
                       "Attach to this chat", "Paste path", "⇧Space", "⌘⇧C", "⌘⇧R", "⌘⌫"] {
            #expect(Self.doc.contains(needle), "docs/UI-SURFACES.md lost `\(needle)`: \(section)")
        }
        // the everywhere tools never leak into Here, and Recent has no Tools row left
        #expect(ToolRows.rows.allSatisfy { $0.pill != .recent }, "Recent is native now; no Tools row: \(section)")
        #expect(ActionConfig.load(user: nil).actions.allSatisfy { !$0.id.hasPrefix("recent") }, "no generic Recent row in Here (CLAUDE.md): \(section)")
    }

    /// Three tabs (owner, 2026-12-13): Tab cycles all of them, one fixed centred size, one name per tab on every surface.
    @Test func threeTabsFixedSizeCentredStayInStep() {
        let section = "docs/UI-SURFACES.md §2.7 Tabs"
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        let recentApp = Self.read("Sources/Lens/App/LensApp+Recent.swift")
        #expect(Pill.allCases.map(\.rawValue) == ["tools", "recent", "screenshots"], "Tab order: \(section)")
        #expect(Pill.allCases.map(\.title) == ["Tools", "Recent Files", "Recent Screenshots"], "one name per tab: \(section)")
        #expect(!HotkeySlot.allCases.map(\.rawValue).contains("shots"), "no `shots` hotkey slot (an old line is ignored): \(section)")
        #expect(ToolRows.rows.map(\.title) == ["Create File", "Grammar fast…", "Format Text", "File Sets", "Quit a Stuck App", "SSH & SCP", "Chrome Tabs & Bookmarks"], "Tools rows 1–7, Pane Shot only under IN <TERMINAL>: \(section)")
        #expect(ToolRows.rows.allSatisfy { !["shot-screenshot", "shot-screenshot-recents", "tools-recent-files"].contains($0.id) }, "no Screenshot / Recent rows in Tools: \(section)")
        for k in ["case .edit", "case .copyText", "case .copyMarkdown", "case .open", "case .openWith"] {
            #expect(recentApp.contains(k), "LensApp+Recent.swift does not handle `\(k)`: \(section)")
        }
        // Tab = next tab, one size, centred on the mouse's screen
        #expect(Self.lensApp.contains("PillKeys.move"), "Tab / ⇧Tab must switch tabs: \(section)")
        #expect(palette.contains("listSize") && palette.contains("func place(size:") && palette.contains("v.midX"), "fixed size / centring: \(section)")
        #expect(recentApp.contains("model.listFocus = .list"), "↑ ↓ must give the Recent list the keyboard (Space marks): \(section)")
        // Recent Screenshots: the screenshot folder with thumbnails, no grid; ⏎ / ⌘O / double-click on one picture = the floating preview
        #expect(palette.contains("ShotList") || Self.read("Sources/Lens/UI/RecentPillView.swift").contains("ShotList.rows"), "Recent Screenshots lost its list: \(section)")
        #expect(!Self.read("Sources/LensCore/RecentPill.swift").contains("recentsGrid"), "the overlay's grid is not a Recent key any more: \(section)")
        let enter = Self.body(of: "recentEnter", in: recentApp) ?? ""
        #expect(enter.contains("recentOpen()") && enter.contains("recentUseHere()"), "⏎ opens in Lens's viewer, or attaches / pastes where the app takes a file: \(section)")
        let openFn = (Self.body(of: "recentOpen", in: recentApp) ?? "") + (Self.body(of: "finishOpen", in: recentApp) ?? "")   // finishOpen: after the off-main kind read
        #expect(openFn.contains("RecentList.openPlan(") && openFn.contains("recentPreview(") && openFn.contains("shotRequest(") && openFn.contains("TextPreviewWindow.shared.show"), "Open: picture → floating preview, 2+ → Screenshot Editor, text → TextPreviewWindow, else the default app: \(section)")
        let open = Self.body(of: "recentRun", in: recentApp) ?? ""
        #expect(!recentApp.contains("qlmanage") && !recentApp.contains("RecentQuickLook"), "Quick Look is gone: ⏎ opens Lens's own viewer: \(section)")
        #expect(!recentApp.contains("NSAlert") && !recentApp.contains("runModal"), "Rename is inline, never a modal dialog: \(section)")
        #expect(recentApp.contains("handleRename") && recentApp.contains("RecentRename.validate"), "inline rename rules: \(section)")
        #expect(open.contains("case .openWith:") && recentApp.contains("OpenWith.menu(for:") && recentApp.contains("recentOpenWith(appPath:"), "Open With: a real submenu on right-click, the app list in ⌘K: \(section)")
        #expect(palette.contains("standardSize") && palette.contains("case .list, .pick, .ask, .saveTo, .sshForm, .scpLine, .grammarFast, .tool: return standardSize"), "one fixed card size across list and tool / form steps: \(section)")
        let pv = Self.body(of: "recentPreview", in: recentApp) ?? ""
        #expect(pv.contains(".preview(") && !pv.contains("NSWorkspace"), "the preview goes through lens-shot, never NSWorkspace / Preview: \(section)")
        #expect(Self.read("rust/ks-core/src/views/file_popup.rs").contains("pub fn show_picture") && Self.read("rust/ks-core/src/app/quick.rs").contains("\"preview\""), "lens-shot serves `preview`: \(section)")
        for needle in ["Tools · Recent Files · Recent Screenshots", "Tab / ⇧Tab", "centred", "Hyper+X", "floating preview"] {
            #expect(Self.doc.contains(needle), "docs/UI-SURFACES.md lost `\(needle)`: \(section)")
        }
        #expect(!Self.doc.contains("Tools · Recent · Here") && !Self.doc.contains("Tools · Recent · Shots") && !Self.doc.contains("Recent Screenshots · SSH · Here"), "docs still name the old strip: \(section)")
        #expect(Self.doc.contains("Screenshot history") == false || Self.doc.contains("Recent Screenshots"), "doctor line name: \(section)")
    }

    /// Grammar fast… (Tools row 2): engine strip, in-window result, history rail, prompt view; the clipboard only on a copy: on every surface.
    @Test func grammarFastEnginesResultAndHistoryStayInStep() {
        let section = "docs/UI-SURFACES.md §3 `grammar-fast`"
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        let app = Self.lensApp
        #expect(ToolRows.rows[1].id == GrammarFast.actionID && ToolRows.rows[5].id == ToolRows.sshScpID && ToolRows.rows[6].id == ToolRows.chromeBookmarksID, "Grammar fast… is row 2, SSH & SCP row 6, Chrome Tabs & Bookmarks row 7: \(section)")
        #expect(palette.contains("grammarToolbar") && palette.contains("grammarRail") && palette.contains("grammarPrompt") && palette.contains("GrammarEngine.allCases"), "Palette lost the engine strip / history rail / prompt view: \(section)")
        let handle = Self.body(of: "handleGrammarFast", in: app) ?? ""
        for key in ["GrammarEngine.forNumber", "grammarShowPrompt", "grammarShowHistory", "newGrammar", "copyGrammar(nil)"] {
            #expect(handle.contains(key), "handleGrammarFast lost `\(key)`: \(section)")
        }
        // the clipboard is touched by a copy only: neither the polish nor its result handler writes it
        #expect(!(Self.body(of: "runGrammar", in: app) ?? "").contains("setClipboard") && !(Self.body(of: "polishGrammar", in: app) ?? "").contains("setClipboard"), "a polish must not overwrite the clipboard: \(section)")
        #expect(!Self.read("Sources/Lens/Core/GrammarAgent.swift").contains("LocalAI") && GrammarEngine.allCases == [.sonnet, .haiku], "Sonnet and Haiku only: \(section)")
        #expect(palette.contains("grammarCopyButton") && palette.contains("grammarCopyButtons"), "the result screen has the copy buttons: \(section)")
        #expect(GrammarFast.footer.contains("⌘⏎") && GrammarFast.footer.contains("⌃C") && GrammarFast.footer.contains("Tab Engine"), "quiet Raycast footer (docs/RAYCAST-UI-PRINCIPLES.md §1): \(section)")
        let doc = Self.read("docs/UI-SURFACES.md")
        #expect(doc.contains("GrammarHistory") && doc.contains("GrammarEngine") && doc.contains("grammar-fast.sh"), "docs/UI-SURFACES.md must describe the upgrade: \(section)")
        #expect(Self.body(of: "buildGrammarSettings", in: app)?.contains("Edit Grammar Prompt…") == true, "Grammar ⚙ lost Edit Grammar Prompt…: \(section)")
    }

    /// Tools row 3 `SSH & SCP`: one panel, three modes (`SSHPanelMode`), the front app's rows under the six: on every surface.
    @Test func sshScpPanelAndToolsSectionStayInStep() {
        let section = "docs/UI-SURFACES.md §2.7 Tools tab: rows 1–6 + IN <APP>, SSH & SCP panel"
        let palette = Self.read("Sources/Lens/UI/Palette.swift")
        #expect(palette.contains("sshPanelStrip") && palette.contains("⌘1–⌘3 Mode") && palette.contains("PaletteSections.tools("), "Palette lost the mode strip / Tools sections: \(section)")
        #expect(Self.lensApp.contains("func switchSSHPanel") && Self.lensApp.contains("SSHPanelMode.mode(for:") && Self.lensApp.contains("openSSHScp"), "LensApp lost the panel's modes: \(section)")
        #expect(Self.body(of: "handleSSHForm", in: Self.lensApp)?.contains("SSHPanelMode.mode(for:") == true
                && Self.body(of: "handleSCPLine", in: Self.lensApp)?.contains("SSHPanelMode.mode(for:") == true, "⌘1–⌘3 / ⌃Tab in both forms: \(section)")
        let builtIn = ActionConfig.load(user: nil).actions
        #expect(!builtIn.contains { $0.id == ToolRows.sshScpID || $0.run == ToolRows.sshScpRun }, "SSH & SCP is a Tools row, never a Here action: \(section)")
        #expect(SSHRows.ids.allSatisfy { id in !builtIn.contains { $0.id == id } }, "the three old ids stay in SSHRows only (dev-run, menu): \(section)")
        #expect(LensKeys.rows(for: .form).contains { $0.keys.contains("⌘1–⌘3") }, "key sheet lost the mode keys: \(section)")
        for needle in ["SSHPanelMode", "SSH & SCP", "sshPanelStrip", "IN <APP>", "tool-ssh-scp", "PaletteSections.tools"] {
            #expect(Self.doc.contains(needle), "docs/UI-SURFACES.md lost `\(needle)`: \(section)")
        }
    }

    /// Bansho merge Phase 2: Hyper+X, the Shots / Tools screenshot rows and the doctor line go to lens-shot, on every surface.
    @Test func screenshotHelperStaysInStep() {
        let section = "docs/UI-SURFACES.md §2.7 Pills, Tools rows and global hotkeys (Screenshot helper)"
        let hyperX = Self.body(of: "screenshotKey", in: Self.lensApp)
        #expect(Body.has("sendToShotHelper(.screenshot([])", in: hyperX), "Hyper+X must go to lens-shot: \(section)")
        #expect(Self.lensApp.contains("ShotHelper.request(ofRun: item.action.run)") && Self.lensApp.contains("ShotHelperService.shared.start"), "palette run / reload: \(section)")
        #expect(Self.lensApp.contains("ShotHelperService.shared.stop()"), "Lens must stop its helper at quit: \(section)")
        #expect(Self.read("Sources/Lens/UI/Palette.swift").contains("ShotHelper.needsHelper"), "rows must grey out when the helper gave up: \(section)")
        #expect(Self.read("Sources/Lens/Support/Doctor.swift").contains("ShotHelperClient.state"), "`Lens doctor` lost the Screenshot helper line: \(section)")
        #expect(Self.read("Sources/Lens/Core/ShotHelperService.swift").contains("Process()"), "lens-shot must be started with Process, never launchd / open (spike S1)")
        #expect(!Self.read("Sources/Lens/Core/ShotHelperService.swift").contains("/usr/bin/open"), "lens-shot must not be started with open (spike S1)")
        #expect(Self.read("Makefile").contains("build --release -p lens-shot") && Self.read("Makefile").contains("MacOS/lens-shot"), "make must build and bundle lens-shot")
        for needle in ["Screenshot helper", "lens-shot", "lens-shot.sock", "lens-shot.toml", "Application Support/Lens/screenshots"] {
            #expect(Self.doc.contains(needle), "docs/UI-SURFACES.md lost `\(needle)`: \(section)")
        }
        let line = DoctorReport.formatText({
            var r = DoctorReport(accessibility: true, mdgenPath: nil, rexPath: nil,
                                 settings: .init(exists: false, actionCount: 0),
                                 ssh: .init(iniExists: false, iniHosts: 0, iniFolders: 0, sshConfigHosts: 0), hotkey: "x")
            r.shotHelper = .init(binaryExists: true, state: nil, ownVersion: "1")
            return r
        }())
        #expect(line.contains("Screenshot helper "), "doctor text lost the Screenshot helper line")
    }
}

@Suite("Look guard")
struct LookGuardTests {
    @Test func cardSurfacesUseTheThemedCardAndTheOrbKeepsGlass() {
        for f in ["Palette", "ActivityPanel", "ChangeToast"] {
            let src = UIConsistencyGuardTests.read("Sources/Lens/UI/\(f).swift")
            #expect(src.contains(".lensCard(cornerRadius:"), "\(f) must draw the themed card: glass or opaque by [theme] style (docs/UI-SURFACES.md §2.5)")
            #expect(!src.contains(".lensGlass(cornerRadius:"), "\(f) went back to glass: only the orb and pip are glass")
            #expect(!src.contains("Color.accentColor"), "\(f): the selection / accent uses LensInk, not the system accent")
        }
        #expect(UIConsistencyGuardTests.read("Sources/Lens/UI/GrammarBadge.swift").contains(".lensGlassCapsule("))
        #expect(UIConsistencyGuardTests.read("Sources/Lens/UI/ActivityPip.swift").contains(".lensGlassCapsule("))
    }

    @Test func removedTextConstantMatchesDiffInk() {
        let src = UIConsistencyGuardTests.read("Sources/Lens/UI/LensSurface.swift")
        #expect(src.contains("Color(red: 1.00, green: 0.66, blue: 0.64)"))   // DiffInk.removed(.dark) = LensTheme.removedText
    }
}

/// SSH / SCP / Pane Shot polish (2026-12-13): the Rex session switch, the remembered chip, ⌃U / ⌃O, the failure toast, the pane picker.
@Suite("SSH, SCP and Pane Shot polish stays in step")
struct SSHSCPPolishGuardTests {
    static let app = UIConsistencyGuardTests.lensApp
    static let palette = UIConsistencyGuardTests.read("Sources/Lens/UI/Palette.swift")
    static let doc = UIConsistencyGuardTests.doc

    @Test func openSessionSwitchesOnEnterAndReplacesOnCommandEnter() {
        let connect = UIConsistencyGuardTests.body(of: "connectSSH", in: Self.app) ?? ""
        #expect(Self.app.contains("func connectSSH(replace: Bool") && connect.contains("switchToOpenSession"), "⏎ must switch to an open session, never kill it")
        #expect((UIConsistencyGuardTests.body(of: "handleSSHForm", in: Self.app) ?? "").contains("connectSSH(replace: true)"), "⌘⏎ replaces")
        #expect(Self.palette.contains("Session “\\(model.sshTarget)” is open · ⏎ Switch · ⌘⏎ Replace"), "the banner's words")
        #expect(Self.palette.contains("⏎ Switch   ⌘⏎ Replace") && Self.palette.contains("var sshOpenSession"))
        let spaces = UIConsistencyGuardTests.read("Sources/Lens/Core/SSHSpaces.swift")
        #expect(spaces.contains("--autostart=false ls --json") && spaces.contains("static func switchTo"))
        let cli = UIConsistencyGuardTests.read("Sources/Lens/main.swift")
        #expect(cli.contains("ssh-space"), "the CLI keeps replacing")
        #expect(Self.doc.contains("Session “HOST” is open · ⏎ Switch · ⌘⏎ Replace"), "docs/UI-SURFACES.md §2.2 / §2.3: the banner")
    }

    @Test func rememberedThenRunHasAChipAndExpires() {
        #expect(Self.palette.contains("rememberedChip") && Self.palette.contains("sshRunRemembered"))
        #expect((UIConsistencyGuardTests.body(of: "openSSHForm", in: Self.app) ?? "").contains("freshSSHRunMemory()"), "only fresh values prefill")
        #expect(Self.doc.contains("`remembered ×`") && Self.doc.contains("24 hours"))
    }

    @Test func uploadFromAnyAppAndPickFiles() {
        let recent = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp+Recent.swift")
        #expect(!recent.contains("model.inTerminal {   // ⌃U"), "⌃U on the Recent tabs is not terminal-only any more")
        #expect(recent.contains("recentRun(.upload)"))
        #expect((UIConsistencyGuardTests.body(of: "handleSCPLine", in: Self.app) ?? "").contains("pickUploadFiles()"), "⌃O in Send")
        #expect(Self.palette.contains("Pick files…") && Self.palette.contains("⌃O Pick files"))
        #expect(LensKeys.table.contains { $0.keys == "⌃O" } && LensKeys.table.contains { $0.keys == "⌘⏎" && $0.scope == "form" })
        #expect(Self.doc.contains("⌃O") && Self.doc.contains("Pick files…"))
    }

    @Test func failedTransfersWarnWithAToast() {
        #expect(Self.app.contains("jobs.transferFailed") && Self.app.contains("TransferFailure.toast"))
        #expect(UIConsistencyGuardTests.read("Sources/Lens/Core/JobCenter.swift").contains("transferFailed?("))
        #expect(Self.doc.contains("Upload failed") && Self.doc.contains("Download failed"))
    }

    @Test func paneShotOffersASessionPickerOutsideRex() {
        #expect(Self.app.contains("startPaneShotPicker") && Self.app.contains("paneShotSpec") && Self.app.contains("No Rex session is open"))
        #expect(Self.palette.contains("Pick Rex session"))
        #expect(Self.doc.contains("Pane Shot › Pick Rex session"))
    }
}

/// Cross-surface cohesion & intent-equivalence guards (2026-12-13):
/// 1. Multi-select actions must never silently truncate to `.first` (Hyper+X vs Hyper+S parity).
/// 2. Dedicated tool panels (`Grammar fast…`, `SSH & SCP`) own their own ⚙ scope instead of leaking unrelated front-app settings.
@Suite("Cross-surface cohesion and intent equivalence")
struct CrossSurfaceCohesionGuardTests {
    static let app = UIConsistencyGuardTests.lensApp
    static let doc = UIConsistencyGuardTests.doc

    @Test func editScreenshotForwardsAllSelectedImagesLikeHyperX() {
        #expect(RecentCommand.editScreenshot.shotRequest(paths: ["/a.png"]) == .edit("/a.png"))
        #expect(RecentCommand.editScreenshot.shotRequest(paths: ["/a.png", "/b.png"]) == .merge(["/a.png", "/b.png"]),
                "2+ marked screenshots in Hyper+S must open stacked & numbered in the screenshot editor (same as Hyper+X Recents), never drop paths[1...]")
        #expect(RecentCommand.copyText.shotRequest(paths: ["/a.png", "/b.png"]) == .copyText(["/a.png", "/b.png"]))
    }

    @Test func headerGearScopeFollowsDedicatedToolPanel() {
        // Opening Grammar fast… from Terminal must NEVER show SSH / ssh.ini / File Sets in ⚙
        #expect(ActionSettingsScope.forPaletteMode(isGrammar: true, isSSHOrSCP: false, bundleID: "com.apple.Terminal", url: nil) == .grammar)
        // Opening SSH & SCP from Outlook/Chrome must show SSH/SCP settings in ⚙
        #expect(ActionSettingsScope.forPaletteMode(isGrammar: false, isSSHOrSCP: true, bundleID: "com.microsoft.Outlook", url: nil) == .scp)
        // On the main palette list, ⚙ still follows the frontmost app
        #expect(ActionSettingsScope.forPaletteMode(isGrammar: false, isSSHOrSCP: false, bundleID: "com.apple.Terminal", url: nil) == .scp)
        #expect(ActionSettingsScope.forPaletteMode(isGrammar: false, isSSHOrSCP: false, bundleID: "com.microsoft.Outlook", url: nil) == .writing)

        let grammarMenu = UIConsistencyGuardTests.body(of: "buildGrammarSettings", in: Self.app) ?? ""
        #expect(!grammarMenu.isEmpty, "LensApp.buildGrammarSettings must exist for .grammar ⚙ scope")
        #expect(!grammarMenu.contains("addServersINI") && !grammarMenu.contains("menuSSHConfig") && !grammarMenu.contains("addFileSetsShortcut"),
                "Grammar fast… ⚙ menu must never include SSH config, ssh.ini, or File Sets")
        #expect(Self.app.contains("paletteSettingsScope()"), "Palette ⚙ chip and ⌘K must route through paletteSettingsScope()")
        #expect(Self.doc.contains("User-Intent Equivalence"), "docs/UI-SURFACES.md must document User-Intent Equivalence contracts")
    }
}

/// ⌘K action menu, terminal-only Pane Shot, Grammar Tab (2026-12-13): code, key sheet and docs move together.
@Suite("⌘K action menu, Pane Shot and Grammar Tab stay in step")
struct QuickMenuGuardTests {
    static let doc = UIConsistencyGuardTests.doc
    static let section = "docs/UI-SURFACES.md §2.9 ⌘K Action Menu"

    @Test func everyKeySurfaceOpensTheSearchableMenuNeverTheGear() {
        let app = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp.swift")
        let quick = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp+QuickActions.swift")
        let recent = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp+Recent.swift")
        let palette = UIConsistencyGuardTests.read("Sources/Lens/UI/Palette.swift")
        #expect(app.contains("quickMenuAvailable, openQuickMenu()") || app.contains("quickMenuAvailable { openQuickMenu()"), "⌘K opens the menu before any step's own handler: \(Self.section)")
        #expect(!app.contains("case .actionMenu: openSettingsMenuFromKeyboard()"), "⌘K never drops the ⚙ menu any more: \(Self.section)")
        #expect(recent.contains("case .menu: toggleQuickMenu()"), "Recent tabs use the same menu: \(Self.section)")
        for key in ["QuickCatalog.recent", "QuickCatalog.grammar", "QuickCatalog.ssh", "QuickCatalog.tool", "QuickCatalog.toolsRow"] {
            #expect(quick.contains(key), "LensApp+QuickActions.swift lost `\(key)`: \(Self.section)")
        }
        #expect(palette.contains("QuickMenuCard") && palette.contains("toggleQuickMenu") && palette.contains("⌘K"), "footer cue + overlay: \(Self.section)")
        #expect(palette.contains("openSettingsMenu") && palette.contains("gearshape"), "the ⚙ chip stays: \(Self.section)")
        #expect(QuickText.footerCue == "⌘K Actions" && QuickText.searchPlaceholder == "Search actions…")
    }
    @Test func theCardUsesTheThemeNeverTheSystemAccentOrGlass() {
        let v = UIConsistencyGuardTests.read("Sources/Lens/UI/QuickMenuView.swift")
        #expect(!v.contains("Color.accentColor") && !v.contains("lensGlass") && !v.contains(".glassEffect"), "theme ink only: \(Self.section)")
        #expect(v.contains("LensInk.") && v.contains("width: CGFloat = 330") && v.contains("maxHeight: CGFloat = 500"))
        #expect(v.contains("Divider()"), "distinct sections must be separated by a divider (docs/RAYCAST-UI-PRINCIPLES.md §3)")
    }
    @Test func theKeysAndTheDocsAreListed() {
        for s in ["QuickActionFilter", "QuickCatalog", "QuickMenuCard", "`⌘K Actions`", "GrammarEngine.cycled", "Search actions…", "Format Text` (`.tool`)"] {
            #expect(Self.doc.contains(s), "docs/UI-SURFACES.md must mention \(s): \(Self.section)")
        }
        #expect(LensKeys.rows(for: .palette).contains { $0.keys == "⌘K" && $0.does.contains("Search") })
        #expect(LensKeys.rows(for: .grammarFast).contains { $0.keys == "Tab  ⇧Tab" })
    }
    @Test func paneShotIsTerminalOnlyEverywhere() {
        #expect(!ToolRows.rows.contains { $0.id == "shot-pane-shot" })
        let palette = UIConsistencyGuardTests.read("Sources/Lens/UI/Palette.swift")
        #expect(palette.contains("ToolRows.paneShotAction(bundleID: ctx.bundleID, rex: rexFound)"), "Pane Shot joins the app rows of a terminal only")
        #expect(Self.doc.contains("Pane Shot is NOT a global row") && Self.doc.contains("IN <TERMINAL>"))
        #expect(!LensKeys.table.contains { $0.does.contains("6 Pane Shot") })
    }
    @Test func grammarTabCyclesTheEngine() {
        let app = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp.swift")
        let palette = UIConsistencyGuardTests.read("Sources/Lens/UI/Palette.swift")
        let handle = UIConsistencyGuardTests.body(of: "handleGrammarFast", in: app) ?? ""
        #expect(handle.contains("cycled(forward: !k.shift"), "Tab / ⇧Tab cycle the engine")
        #expect(!handle.contains("grammarFocusRequest"), "Tab no longer swaps the pane focus")
        #expect(!palette.contains("grammarShowFMInfo") && !app.contains("grammarShowFMInfo") && !palette.contains("AppleFMInfoCard"), "the Apple FM ⓘ card is gone")
    }

    @Test func raycastUIPrinciplesStayEnforced() {
        let palette = UIConsistencyGuardTests.read("Sources/Lens/UI/Palette.swift")
        let recent = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp+Recent.swift")
        let raycastDoc = UIConsistencyGuardTests.read("docs/RAYCAST-UI-PRINCIPLES.md")
        #expect(raycastDoc.contains("Quiet, Scannable Footers") && raycastDoc.contains("Never Hijack the User's Input"))
        // Quiet Grammar fast… footer (no ⌘1 / ⌘2 / ⌘P / ⌘H / ⌘N / ⌘E wall)
        #expect(!GrammarFast.footer.contains("⌘1") && !GrammarFast.footer.contains("⌘P") && !GrammarFast.footer.contains("⌘H") && !GrammarFast.footer.contains("⌘E"))
        // Prompt preview is a floating overlay, never replacing grammarEditor
        #expect(palette.contains("grammarPromptOverlay") && !palette.contains("if model.grammarShowPrompt { grammarPrompt } else { grammarEditor }"))
        // one prompt for Sonnet and Haiku: the bundled grammar-prompt/prompt.md (or your grammar-prompt.md)
        #expect(UIConsistencyGuardTests.read("Resources/grammar-prompt/prompt.md").contains("Markdown only when the text needs it"))
        // Space in Recent marks AND advances selection to the next row
        #expect(recent.contains("if model.selected + 1 < rows.count, !rows[model.selected + 1].isSearch { model.selected += 1 }"))
    }

    // MARK: Format Text: Find, Expand, inline Save (docs/UI-SURFACES.md §2.10)

    @Test func formatTextFindExpandSaveAreOnEverySurface() {
        let doc = UIConsistencyGuardTests.read("docs/UI-SURFACES.md")
        let pasteView = UIConsistencyGuardTests.read("Sources/Lens/UI/PasteToolsView.swift")
        let window = UIConsistencyGuardTests.read("Sources/Lens/UI/FormatPreviewWindow.swift")
        let tools = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp+Tools.swift")
        let quick = UIConsistencyGuardTests.read("Sources/Lens/App/LensApp+QuickActions.swift")
        for s in ["FormatPreviewWindow.swift", "FormatPreviewKey", "PreviewFind", "FormatSaveName", "Expand Preview", "Find in Preview", "1040 × 720"] {
            #expect(doc.contains(s), "docs/UI-SURFACES.md §1 / §2.10 must mention \(s)")
        }
        // palette and window run the same key intents; the window is the theme's dark card, never the system accent or glass
        #expect(tools.contains("FormatPreviewKey.intent(") && window.contains("FormatPreviewKey.intent("))
        #expect(!window.contains("Color.accentColor") && !window.contains(".glassEffect") && !window.contains("lensGlass") && !window.contains("NSSavePanel") && !window.contains("NSAlert"))
        #expect(window.contains("width: 1040, height: 720") && window.contains(".darkAqua") && window.contains("LensInk."))
        // ⌘K rows run the same code as the keys
        #expect(quick.contains("\"tool.find\"") && quick.contains("\"tool.expand\"") && quick.contains("expandPreview(s)"))
        // Raycast principles: no ⌘1–⌘4 badges on the pills, the Expand chip is in the palette's pane
        #expect(!pasteView.contains("\"⌘\\(m.index + 1)\"") && !pasteView.contains("(⌘\\(m.index + 1)"), "no ⌘1–⌘4 on the mode pills")
        #expect(pasteView.contains("FormatResultView(") && pasteView.contains("FormatSaveBar("))
        #expect(!LensKeys.rows(for: .tool).contains { $0.keys.contains("⌘1") }, "no ⌘1–⌘4 row on the key sheet")
        #expect(LensKeys.rows(for: .tool).contains { $0.keys == "⌘F  ⌃F" })
        let ids = QuickCatalog.tool(.formatText, mode: .prettyPrint).map(\.id)
        #expect(ids.contains("tool.find") && ids.contains("tool.expand") && ids.contains("tool.save"))
    }
}
