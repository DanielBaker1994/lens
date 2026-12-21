import Testing
@testable import LensCore

@Suite struct QuickActionFilterTests {
    let list = [
        QuickAction(id: "a", title: "SSH — Connect to Server", symbol: "terminal", shortcut: "⌘1", keywords: ["login"]),
        QuickAction(id: "b", title: "SCP ↓ Download from Server", subtitle: "fetch files", symbol: "arrow.down.doc", shortcut: "⌘2"),
        QuickAction(id: "c", title: "Open in Screenshot Editor", symbol: "pencil", shortcut: "⌘E", keywords: ["edit"]),
        QuickAction(id: "d", title: "Reveal in Finder", symbol: "folder", shortcut: "⌘⇧R", disabledReason: "no local file"),
    ]

    @Test func emptyQueryKeepsEverythingInOrder() {
        #expect(QuickActionFilter.filter(list, query: "  ").map(\.id) == ["a", "b", "c", "d"])
    }
    @Test func substringTitleSubtitleKeywordAndShortcut() {
        #expect(QuickActionFilter.filter(list, query: "download").map(\.id) == ["b"])
        #expect(QuickActionFilter.filter(list, query: "fetch").map(\.id) == ["b"], "subtitle")
        #expect(QuickActionFilter.filter(list, query: "login").map(\.id) == ["a"], "keyword")
        #expect(QuickActionFilter.filter(list, query: "⌘2").map(\.id) == ["b"], "shortcut")
        #expect(QuickActionFilter.filter(list, query: "edit").map(\.id) == ["c"], "title word + keyword, as the Recent screenshot menu is filtered")
    }
    @Test func fuzzyLettersInOrderAndEveryWordMustMatch() {
        #expect(QuickActionFilter.filter(list, query: "dwnld").map(\.id) == ["b"])
        #expect(QuickActionFilter.filter(list, query: "server dow").map(\.id) == ["b"])
        #expect(QuickActionFilter.filter(list, query: "server zzz").isEmpty)
    }
    @Test func prefixRanksAboveSubstring() {
        let l = [QuickAction(id: "x", title: "Copy Path", symbol: "link", keywords: ["reveal"]), QuickAction(id: "y", title: "Reveal in Finder", symbol: "folder")]
        #expect(QuickActionFilter.filter(l, query: "rev").map(\.id) == ["y", "x"])
    }
    @Test func resultsKeepTheirShortcutAndReason() {
        let r = QuickActionFilter.filter(list, query: "reveal")
        #expect(r.count == 1 && r[0].shortcut == "⌘⇧R" && r[0].disabledReason == "no local file")
    }
    @Test func cursorSkipsDisabledRows() {
        var l = list; l[0].disabledReason = "off"; l[2].disabledReason = "off"
        #expect(QuickActionCursor.first(l) == 1)
        #expect(QuickActionCursor.move(l, from: 1, delta: 1) == 1, "c and d are off: stays on b")
        #expect(QuickActionCursor.move(list, from: 1, delta: 1) == 2)
        #expect(QuickActionCursor.move(list, from: 2, delta: 1) == 2, "d is disabled: stays")
        #expect(QuickActionCursor.move(list, from: 2, delta: -1) == 1)
        #expect(QuickActionCursor.move(list, from: 0, delta: -1) == 0)
        #expect(QuickActionCursor.first([]) == nil)
    }
}

@Suite struct QuickCatalogTests {
    func ids(_ a: [QuickAction]) -> [String] { a.map(\.id) }
    func shortcut(_ a: [QuickAction], _ id: String) -> String? { a.first { $0.id == id }?.shortcut }

    @Test func rowKinds() {
        #expect(QuickRowKind.of(run: ToolRows.sshScpRun, id: ToolRows.sshScpID) == .sshScp)
        #expect(QuickRowKind.of(run: GrammarFast.run, id: GrammarFast.actionID) == .grammar)
        #expect(QuickRowKind.of(run: PasteTool.formatText.run, id: "tool-format-text") == .formatText)
        #expect(QuickRowKind.of(run: PasteTool.createFile.run, id: "tool-create-file") == .other)
    }
    @Test func sshScpRowOffersTheThreeModesAndTheConfigs() {
        let a = QuickCatalog.toolsRow(kind: .sshScp, title: "SSH & SCP", appleFMReason: nil)
        #expect(ids(a) == ["open", "ssh.connect", "ssh.download", "ssh.upload", "ssh.servers", "ssh.config"])
        #expect(shortcut(a, "open") == "⏎" && shortcut(a, "ssh.connect") == nil && shortcut(a, "ssh.download") == nil && shortcut(a, "ssh.upload") == nil)
        #expect(a.contains { $0.title == "Edit Servers & Folders…" && $0.section == "Config" } && a.contains { $0.title == "Edit SSH Config…" })
    }
    @Test func grammarRowDimsAppleFMWithItsReason() {
        let a = QuickCatalog.toolsRow(kind: .grammar, title: "Grammar fast…", appleFMReason: "Apple Intelligence is turned off")
        #expect(a.first { $0.id == "grammar.open.appleFM" }?.disabledReason == "Apple Intelligence is turned off")
        #expect(a.first { $0.id == "grammar.open.haiku" }?.isEnabled == true)
        #expect(QuickCatalog.toolsRow(kind: .grammar, title: "Grammar fast…", appleFMReason: nil).allSatisfy { $0.isEnabled })
        #expect(a.contains { $0.title == "Edit Grammar Prompt…" })
    }
    @Test func formatTextRowHasTheFiveModes() {
        let a = QuickCatalog.toolsRow(kind: .formatText, title: "Format Text", appleFMReason: nil)
        #expect(a.prefix(5).map(\.title) == ["Pretty Print", "Text to Table", "To Grep", "To SQL", "Timestamp"])
        #expect(a.prefix(5).compactMap(\.shortcut).isEmpty, "no ⌘1–⌘5 clutter on mode rows")
    }
    @Test func formatTextPanelGroupsFindExpandSave() {
        let a = QuickCatalog.tool(.formatText, mode: .prettyPrint)
        #expect(ids(a) == ["format.pretty-print", "format.table", "format.to-grep", "format.to-sql", "format.timestamp", "tool.copy-close", "tool.copy", "tool.save", "tool.find", "tool.expand", "keys"])
        #expect(a.first { $0.id == "tool.find" }?.title == "Find in Preview" && shortcut(a, "tool.find") == "⌘F" && a.first { $0.id == "tool.find" }?.section == "Preview")
        #expect(a.first { $0.id == "tool.expand" }?.title == "Expand Preview" && shortcut(a, "tool.expand") == nil)
        #expect(a.first { $0.id == "tool.save" }?.title == "Save to File…" && shortcut(a, "tool.save") == "⌘S" && a.first { $0.id == "tool.save" }?.section == "File")
        #expect(QuickCatalog.tool(.formatText, mode: .table).first { $0.id == "tool.save" }?.title == "Save as Markdown…")
        #expect(a.prefix(5).compactMap(\.shortcut).isEmpty, "no ⌘1–⌘5 clutter on mode rows")
        let sections = a.compactMap(\.section)
        #expect(sections == ["Mode", "Result", "File", "Preview", "Lens"] && Set(sections).count == sections.count)
    }
    @Test func otherRowsRunTheRowAndPathRowsCopy() {
        let plain = QuickCatalog.toolsRow(kind: .other, title: "Create File", appleFMReason: nil)
        #expect(plain.first?.title == "Run Create File" && plain.first?.shortcut == "⏎")
        #expect(shortcut(plain, "keys") == "⌘/" && shortcut(plain, "settings") == "⌘,")
        #expect(!ids(plain).contains("path.copy"))
        let remote = QuickCatalog.toolsRow(kind: .other, title: "Open /x", appleFMReason: nil, path: true, localPath: false)
        #expect(shortcut(remote, "path.copy") == "⌃C" && !ids(remote).contains("path.reveal"))
        #expect(ids(QuickCatalog.toolsRow(kind: .other, title: "Open /x", appleFMReason: nil, path: true, localPath: true)).contains("path.reveal"))
    }
    @Test func grammarPanelRows() {
        let fresh = QuickCatalog.grammar(engine: .haiku, appleFMReason: "off", hasOutput: false, hasHistory: false, showPrompt: false, showHistory: false, busy: false)
        #expect(!ids(fresh).contains("grammar.copy") && !ids(fresh).contains("grammar.clear-history"))
        #expect(shortcut(fresh, "grammar.polish") == "⌘⏎")
        #expect(fresh.first { $0.id == "grammar.polish" }?.section == "Polish")
        #expect(shortcut(fresh, "grammar.engine.haiku") == nil && shortcut(fresh, "grammar.engine.sonnet") == nil && shortcut(fresh, "grammar.engine.appleFM") == nil, "no ⌘1–⌘3 clutter on engines")
        #expect(fresh.first { $0.id == "grammar.engine.appleFM" }?.disabledReason == "off")
        #expect(fresh.first { $0.id == "grammar.prompt" }?.section == "View & History")
        #expect(fresh.first { $0.id == "grammar.edit-prompt" }?.section == "Prompt & Data")
        let full = QuickCatalog.grammar(engine: .sonnet, appleFMReason: nil, hasOutput: true, hasHistory: true, showPrompt: true, showHistory: true, busy: false)
        #expect(ids(full).contains("grammar.copy") && ids(full).contains("grammar.clear-history"))
        #expect(full.first { $0.id == "grammar.prompt" }?.title == "Close Prompt Preview" && full.first { $0.id == "grammar.history" }?.title == "Hide History Rail")
        #expect(shortcut(full, "grammar.copy") == "⌃C" && shortcut(full, "grammar.new") == nil && shortcut(full, "grammar.outlook") == nil)
        #expect(QuickCatalog.grammar(engine: .haiku, appleFMReason: nil, hasOutput: false, hasHistory: false, showPrompt: false, showHistory: false, busy: true)
            .first { $0.id == "grammar.polish" }?.disabledReason != nil)
    }
    @Test func sshPanelRowsFollowTheMode() {
        #expect(ids(QuickCatalog.ssh(mode: .ssh)).filter { $0.hasPrefix("scp.") }.isEmpty)
        #expect(ids(QuickCatalog.ssh(mode: .upload)).contains("scp.pick") && ids(QuickCatalog.ssh(mode: .upload)).contains("scp.swap"))
        let down = QuickCatalog.ssh(mode: .download)
        #expect(!ids(down).contains("scp.pick") && ids(down).contains("scp.swap"))
        #expect(shortcut(QuickCatalog.ssh(mode: .upload), "scp.pick") == "⌃O" && shortcut(down, "scp.swap") == "⌃R")
    }
    @Test func formatTextPanelRows() {
        let a = QuickCatalog.tool(.formatText, mode: .prettyPrint)
        #expect(ids(a).contains("tool.copy-close") && shortcut(a, "tool.copy-close") == "⌘⏎" && shortcut(a, "tool.save") == "⌘S" && shortcut(a, "tool.copy") == "⌘⇧C")
        #expect(a.first { $0.id == "format.pretty-print" }?.subtitle == "Current mode")
    }
    @Test func recentRowsAreTheRightClickMenu() {
        let groups = RecentCommand.groups(count: 1, allImages: true, helper: true, shots: true)
        let a = QuickCatalog.recent(groups, verb: "Open")
        #expect(a.count == groups.flatMap(\.commands).count + 1, "the commands, then Keyboard Shortcuts…")
        #expect(shortcut(a, "recent.open") == "⏎" && shortcut(a, "recent.editScreenshot") == "⌘E" && shortcut(a, "recent.copyPath") == "⌃C" && shortcut(a, "recent.upload") == "⌃U")
        #expect(shortcut(a, "recent.forget") == nil, "Recent Screenshots has no Forget")
        let two = QuickCatalog.recent(RecentCommand.groups(count: 2, allImages: true, helper: true), verb: "Open")
        #expect(shortcut(two, "recent.editScreenshot") == "⌘E" && !two.contains { $0.id == "recent.mergeScreenshots" || $0.id == "recent.useHere" || $0.id == "recent.quickLook" || $0.id == "recent.preview" })
    }
    @Test func recentGroupsAndOpenWith() {
        let a = QuickCatalog.recent(RecentCommand.groups(count: 1, allImages: false, helper: true), verb: "Open")
        #expect(a.compactMap(\.section) == ["Open", "Copy", "Organize", "Lens"], "one divider-headed section per group, none for Pictures on a text file")
        #expect(a.first { $0.id == "recent.open" }?.section == "Open" && a.first { $0.id == "recent.copyPath" }?.section == "Copy" && a.first { $0.id == "recent.upload" }?.section == "Organize")
        let apps = [OpenWithApp(name: "TextEdit", path: "/A/TextEdit.app", isDefault: true), OpenWithApp(name: "Xcode", path: "/A/Xcode.app")]
        let withApps = QuickCatalog.recent(RecentCommand.groups(count: 1, allImages: false, helper: true), verb: "Open", apps: apps)
        #expect(QuickActionFilter.filter(withApps, query: "").allSatisfy { !$0.id.hasPrefix(QuickCatalog.openWithPrefix) }, "no app rows until something is typed")
        #expect(QuickActionFilter.filter(withApps, query: "").count == a.count && !a.contains { $0.id == QuickCatalog.settingsID }, "9 + 1 rows: one screen, zero scrollbar")
        #expect(withApps.first { $0.id.hasPrefix(QuickCatalog.openWithPrefix) }?.appPath == "/A/TextEdit.app", "the row draws the app's own icon")
        #expect(QuickActionFilter.filter(withApps, query: "textedit").first?.id == "openwith./A/TextEdit.app", "⌘K → textedit → ⏎")
        #expect(QuickActionFilter.filter(withApps, query: "textedit").first?.title == "Open With: TextEdit (default)")
        let list = QuickCatalog.openWith(apps)
        #expect(list.map(\.title) == ["Open With: TextEdit (default)", "Open With: Xcode", "Other…"] && list[0].section == "Open With")
        #expect(list.last?.id == QuickCatalog.openWithOtherID)
        let ordered = OpenWithApp.ordered([OpenWithApp(name: "Zed", path: "/z"), OpenWithApp(name: "Xcode", path: "/x"), OpenWithApp(name: "Zed", path: "/z"), OpenWithApp(name: "Lens", path: "/l"), OpenWithApp(name: "TextEdit", path: "/t")],
                                          defaultPath: "/t", excluding: ["/l"])
        #expect(ordered.map(\.name) == ["TextEdit", "Xcode", "Zed"] && ordered[0].isDefault && !ordered[1].isDefault)
    }
}

@Suite struct GrammarEngineCycleTests {
    @Test func tabCyclesAllThreeWhenAppleFMRuns() {
        #expect(GrammarEngine.sonnet.cycled(forward: true, appleFMAvailable: true) == .haiku)
        #expect(GrammarEngine.haiku.cycled(forward: true, appleFMAvailable: true) == .appleFM)
        #expect(GrammarEngine.appleFM.cycled(forward: true, appleFMAvailable: true) == .sonnet)
    }
    @Test func shiftTabGoesBackwards() {
        #expect(GrammarEngine.sonnet.cycled(forward: false, appleFMAvailable: true) == .appleFM)
        #expect(GrammarEngine.appleFM.cycled(forward: false, appleFMAvailable: true) == .haiku)
        #expect(GrammarEngine.haiku.cycled(forward: false, appleFMAvailable: true) == .sonnet)
    }
    @Test func withoutAppleFMOnlySonnetAndHaiku() {
        #expect(GrammarEngine.sonnet.cycled(forward: true, appleFMAvailable: false) == .haiku)
        #expect(GrammarEngine.haiku.cycled(forward: true, appleFMAvailable: false) == .sonnet)
        #expect(GrammarEngine.sonnet.cycled(forward: false, appleFMAvailable: false) == .haiku)
        #expect(GrammarEngine.appleFM.cycled(forward: true, appleFMAvailable: false) == .sonnet, "a remembered Apple FM that can't run is left")
        #expect(GrammarEngine.appleFM.cycled(forward: false, appleFMAvailable: false) == .haiku)
    }
}
