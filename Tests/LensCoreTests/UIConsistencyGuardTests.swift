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
    static let drawer = read("Sources/Lens/UI/ReviewDrawer.swift")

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
                Add a row naming every surface that shows it (palette, menu bar, orb menu, Features by App ▸).
                """)
        }
        for id in registered where !ids.contains(id) {
            Issue.record("docs/UI-SURFACES.md §3 lists `\(id)`, which is no longer in DefaultActions.swift: remove or rename the row.")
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

    // MARK: 3. Harper → Apple FM → Sonnet on every surface that lists writing engines (the bug that bit us)

    @Test func paletteListsHarperFirstForEmailAndWebex() {
        let actions = ActionConfig.load(user: nil).actions
        for (name, bundleID, family) in [
            ("Palette · Email (Outlook)", "com.microsoft.Outlook", ["fix-grammar-harper-email", "fix-grammar-email", "rewrite-email"]),
            ("Palette · Webex", ActionSettingsScope.webexID, ["webex-fix-grammar-harper", "webex-fix-grammar", "webex-rewrite"]),
        ] {
            var c = AppContext()
            c.bundleID = bundleID
            c.focusedEditable = true
            c.focusedRole = "AXTextArea"
            c.selectionReliable = true
            c.refreshEntities()
            let rows = ActionMatcher.items(actions, for: c).map(\.action.id)
            Self.expectOrder(family, in: rows.joined(separator: " "), surface: "\(name) (DefaultActions.swift)", section: Self.engineSection)
        }
    }

    @Test func menuBarFrontAppListsHarperFirst() {
        Self.expectOrder(["· Harper", "· Apple FM", "· Sonnet"], in: Self.body(of: "addFrontApp", in: Self.lensApp),
                         surface: "Top menu bar, front-app group (LensApp.addFrontApp)", section: Self.engineSection)
    }

    @Test func menuBarWritingAIListsHarperFirst() {
        let b = Self.body(of: "buildWritingAI", in: Self.lensApp)
        let surface = "Top menu bar Writing & AI ▸ (LensApp.buildWritingAI)"
        Self.expectOrder(["Use Harper Grammar", "Use Apple Intelligence"], in: b, surface: surface + " toggles", section: Self.engineSection)
        Self.expectOrder(["Harper: ", "Apple FM: ", "Sonnet: "], in: b, surface: surface + " status rows", section: Self.engineSection)
    }

    @Test func menuBarFeaturesByAppListsHarperFirstInEverySection() {
        let surface = "Top menu bar Features by App ▸ (LensApp.buildFeatures)"
        guard let b = Self.body(of: "buildFeatures", in: Self.lensApp) else {
            Issue.record("\(surface): anchor function not found; update the guard and \(Self.engineSection)")
            return
        }
        // every "· Apple FM" row needs its own "· Harper" row right before it in the same section (Email, Webex)
        let marks = b.matches(of: /· (Harper|Apple FM)"/).map { String($0.1) }
        #expect(marks == ["Harper", "Apple FM", "Harper", "Apple FM"],
                "\(surface) drifted: expected Harper → Apple FM in both Email and Webex, found \(marks). See \(Self.engineSection).")
    }

    @Test func writingGearMenuListsHarperFirst() {
        Self.expectOrder(["Use Harper Grammar", "Use Apple Intelligence"], in: Self.body(of: "buildWritingSettings", in: Self.lensApp),
                         surface: "Header ⚙ menu .writing (LensApp.buildWritingSettings)", section: Self.engineSection)
    }

    @Test func orbContextMenuListsHarperFirst() {
        Self.expectOrder(["· Harper", "· Apple FM"], in: Self.body(of: "buildContextMenu", in: Self.appButton),
                         surface: "Orb right-click menu (AppButton.buildContextMenu)", section: Self.engineSection)
    }

    @Test func reviewDrawerEngineBarListsHarperFirst() {
        // the chip row: the bare `harperChip` call, then the Apple FM and Sonnet engine chips
        let bar = Self.drawer.firstMatch(of: /(?m)^\s*harperChip\s*$/).map { String(Self.drawer[$0.range.lowerBound...]) }
        Self.expectOrder(["harperChip", "title: \"Apple FM\"", "title: \"Sonnet\""], in: bar,
                         surface: "Review Drawer engine bar (ReviewDrawer.swift harperChip)", section: Self.engineSection)
    }

    @Test func doctorListsHarperFirst() {
        Self.expectOrder(["\"Harper\"", "\"Apple AI\"", "\"Sonnet\""],
                         in: Self.body(of: "formatText", in: Self.read("Sources/LensCore/DoctorReport.swift")),
                         surface: "Lens doctor (DoctorReport.formatText)", section: Self.engineSection)
    }

    @Test func directRunIDsAreRealActions() {
        // menu bar / orb / drawer shortcuts run default actions by id: a renamed action must not silently break them
        let ids = Set(ActionConfig.load(user: nil).actions.map(\.id))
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
            ("Review Drawer (ReviewDrawer.swift)", Self.drawer),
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

    // MARK: 5. movable panels drag from their header on macOS 27 and by background

    @Test func movablePanelsDrag() {
        for file in ["Sources/Lens/UI/ActivityPanel.swift", "Sources/Lens/UI/Palette.swift", "Sources/Lens/UI/ReviewDrawer.swift"] {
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
        for title in ["Pin Local Folder…", "Pin Server Folder…", "Edit Servers & Common Paths…"] {
            #expect(mgmt.contains("\"\(title)\""), "LensApp.addFolderManagement lost `\(title)`: see docs/UI-SURFACES.md §2.2 SCP / Folders")
        }
        for (surface, fn) in [("Top menu bar Directories & Paths ▸", "buildDirectories"), ("Header ⚙ menu .scp", "buildFolderSettings")] {
            let b = Self.body(of: fn, in: Self.lensApp) ?? ""
            #expect(b.contains("addFolderManagement("), "\(surface) (LensApp.\(fn)) no longer calls addFolderManagement: see docs/UI-SURFACES.md §2.2")
            #expect(b.contains("addClearDirectories("), "\(surface) (LensApp.\(fn)) no longer calls addClearDirectories: see docs/UI-SURFACES.md §2.2")
        }
        for fn in ["addClearDirectories", "addResetDismissed"] {
            #expect((Self.body(of: fn, in: Self.lensApp) ?? "").contains("guard "),
                    "LensApp.\(fn) must hide itself when there is nothing to clear (no greyed-out rows): docs/UI-SURFACES.md §2.4")
        }
    }

    // MARK: 7. every screenshot the showcase links exists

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
        for anchor in ["addFrontApp", "buildWritingAI", "buildFeatures", "buildWritingSettings", "buildContextMenu", "harperChip",
                       "formatText", "addFolderManagement", "buildDirectories", "buildFolderSettings", "NavigationKey",
                       "windowDragArea", "UIConsistencyGuardTests"] {
            #expect(Self.doc.contains(anchor), "docs/UI-SURFACES.md no longer mentions `\(anchor)`, which UIConsistencyGuardTests checks")
        }
    }
}
