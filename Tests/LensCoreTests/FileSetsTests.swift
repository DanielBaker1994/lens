import Foundation
import Testing
@testable import LensCore

/// Mark files on screen → file sets: what the terminal shows becomes absolute paths, the filter (globs, `!` rejects)
/// narrows what is shown, marks key on the file (not the row), and sets only ever change their own list.
@Suite struct ScreenFilesTests {
    let home = "/Users/me"
    /// a fake disk: these exist, folders end in /
    let disk: Set<String> = [
        "/Users/me/src/lens/Makefile", "/Users/me/src/lens/README.md", "/Users/me/src/lens/PRODUCT.pdf",
        "/Users/me/src/lens/PRODUCT.png", "/Users/me/src/lens/docs/", "/Users/me/src/lens/docs/SHOWCASE.pdf",
        "/Users/me/src/lens/docs/SHOWCASE.png", "/Users/me/src/lens/docs/review/", "/Users/me/src/lens/docs/review/AUDIT.pdf",
        "/Users/me/src/twigly/Makefile", "/Users/me/notes.txt",
    ]
    func kind(_ p: String) -> ScreenFiles.Kind? { disk.contains(p) ? .file : disk.contains(p + "/") ? .folder : nil }

    @Test func lsColumnsResolveAgainstThePromptFolder() {
        let screen = """
        ~/src/lens main ❯ ls
        Makefile   PRODUCT.pdf   README.md   docs   nothere.txt
        ~/src/lens main ❯ git status --short
        ?? docs/SHOWCASE.pdf
         M README.md
        ~/src/lens main ❯
        """
        let f = ScreenFiles.find(screen, cwd: nil, home: home, kind: kind)
        #expect(f.map(\.display) == ["Makefile", "PRODUCT.pdf", "README.md", "docs/", "docs/SHOWCASE.pdf"])
        #expect(f[0].path == "/Users/me/src/lens/Makefile")
        #expect(f[0].source == "ls")
        #expect(f[3].isFolder)
        #expect(f[4].source == "git status --short")
    }

    @Test func rexCwdIsUsedWhenThePromptShowsNoFolder() {
        let f = ScreenFiles.find("$ ls\nMakefile README.md\n$ ", cwd: "/Users/me/src/lens", home: home, kind: kind)
        #expect(f.map(\.path) == ["/Users/me/src/lens/Makefile", "/Users/me/src/lens/README.md"])
    }

    @Test func outputAboveTheFirstPromptUsesThatPromptsFolder() {
        let f = ScreenFiles.find("Makefile  README.md\n~/src/lens ❯ ", cwd: nil, home: home, kind: kind)
        #expect(f.map(\.path) == ["/Users/me/src/lens/Makefile", "/Users/me/src/lens/README.md"])
    }

    @Test func aCdBetweenCommandsChangesTheFolderOfLaterOutput() {
        let screen = """
        ~/src/lens ❯ ls
        Makefile
        ~/src/twigly ❯ ls
        Makefile
        """
        let f = ScreenFiles.find(screen, cwd: nil, home: home, kind: kind)
        #expect(f.map(\.path) == ["/Users/me/src/lens/Makefile", "/Users/me/src/twigly/Makefile"])
    }

    @Test func sameFileSeenTwiceIsOneRow() {
        let screen = "~/src/lens ❯ ls\nMakefile ./Makefile\n~/src/lens ❯ cat /Users/me/src/lens/Makefile ~/src/lens/Makefile"
        let f = ScreenFiles.find(screen, cwd: nil, home: home, kind: kind)
        #expect(f.map(\.path) == ["/Users/me/src/lens/Makefile"])
    }

    @Test func longListingKeepsOnlyTheName() {
        let screen = """
        ~/src/lens ❯ ls -la
        total 48
        drwxr-xr-x@  5 me  staff   160 Dec  5 13:27 docs
        -rw-r--r--@  1 me  staff  3120 Dec  5 13:27 Makefile
        lrwxr-xr-x   1 me  staff    11 Dec  5 13:27 README.md -> other.md
        """
        let f = ScreenFiles.find(screen, cwd: nil, home: home, kind: kind)
        #expect(f.map(\.display) == ["docs/", "Makefile", "README.md"])
    }

    @Test func grepAndCompilerLocationsDropLineNumbers() {
        let f = ScreenFiles.find("~/src/lens ❯ grep -n foo *\nREADME.md:12: foo\nMakefile:3:1: foo", cwd: nil, home: home, kind: kind)
        #expect(f.map(\.display) == ["README.md", "Makefile"])
    }

    @Test func outputLinesStartingWithHashAreNotPrompts() {
        // `# heading` in cat output must not reset the command to "heading"
        let f = ScreenFiles.find("~/src/lens ❯ cat README.md\n# Makefile notes\nMakefile", cwd: nil, home: home, kind: kind)
        #expect(f.allSatisfy { $0.source == "cat README.md" })
    }

    @Test func serverPaneTrustsLsAndKeepsPathsAsThePromptShows() {
        let screen = """
        admin@box:~/logs$ ls -F
        app.log  archive/  run*  total
        admin@box:~/logs$ echo done see /etc/hosts and the plan
        """
        let f = ScreenFiles.find(screen, cwd: nil, home: home, host: "box") { _ in nil }
        #expect(f.map(\.id) == ["box:~/logs/app.log", "box:~/logs/archive", "box:~/logs/run", "box:~/logs/total", "box:/etc/hosts"])
        #expect(f[1].isFolder && f[1].display == "archive/")
        // prose on a non-listing line ("done", "see", "plan") is not a file
        #expect(!f.contains { $0.display == "plan" })
    }

    @Test func serverFileAndLocalFileWithTheSamePathAreDifferent() {
        let a = ScreenFile(display: "a", path: "/tmp/a"), b = ScreenFile(display: "a", path: "/tmp/a", host: "box")
        #expect(a.id != b.id)
    }

    @Test func promptCommandParsing() {
        #expect(ScreenFiles.commandOnPrompt("~/src/lens main ❯ ls -la") == "ls -la")
        #expect(ScreenFiles.commandOnPrompt("admin@lens-test ~ % ls") == "ls")
        #expect(ScreenFiles.commandOnPrompt("me@host:~/x$ git status") == "git status")
        #expect(ScreenFiles.commandOnPrompt("❯ ls") == "ls")
        #expect(ScreenFiles.commandOnPrompt("~/src/lens ❯") == "")
        #expect(ScreenFiles.commandOnPrompt("# a comment") == nil)
        #expect(ScreenFiles.commandOnPrompt("Makefile   README.md") == nil)
    }
}

@Suite struct FileFilterTests {
    func pass(_ q: String, _ s: String) -> Bool { FileFilter.parse(q).matches(s) }

    @Test func globsWithoutASlashMatchTheName() {
        #expect(pass("*.png", "PRODUCT.png"))
        #expect(pass("*.png", "docs/SHOWCASE.png"))
        #expect(pass("**.png", "docs/review/a.png"))
        #expect(!pass("*.png", "PRODUCT.pdf"))
        #expect(pass("*.PNG", "x.png"))                 // case-insensitive, like the Mac's disks
        #expect(pass("PRODUCT.*", "PRODUCT.html"))
        #expect(pass("[A-Z]*.md", "README.md"))
        #expect(!pass("[!R]*.md", "README.md"))
        #expect(pass("?akefile", "Makefile"))
    }

    @Test func globsWithASlashMatchThePathAndOnlyDoubleStarCrossesFolders() {
        #expect(pass("docs/*.pdf", "docs/SHOWCASE.pdf"))
        #expect(!pass("docs/*.pdf", "docs/review/AUDIT.pdf"))
        #expect(pass("docs/**/*.pdf", "docs/review/AUDIT.pdf"))
        #expect(pass("docs/**/*.pdf", "docs/SHOWCASE.pdf"))   // **/ also means no folder at all
        #expect(pass("**/review/*", "docs/review/AUDIT.pdf"))
    }

    @Test func rejectsDropMatches() {
        #expect(pass("!*.png", "PRODUCT.pdf"))
        #expect(!pass("!*.png", "PRODUCT.png"))
        #expect(!pass("*.pdf !review", "docs/review/AUDIT.pdf"))
        #expect(pass("*.pdf !review", "docs/SHOWCASE.pdf"))
        #expect(pass("!", "anything"))                          // a lone ! is ignored
    }

    @Test func plainWordsArePartsOfThePath() {
        #expect(pass("show", "docs/SHOWCASE.pdf"))
        #expect(pass("docs pdf", "docs/SHOWCASE.pdf"))          // every word must hold
        #expect(!pass("docs png", "docs/SHOWCASE.pdf"))
        #expect(pass(".png", "PRODUCT.png"))
    }

    @Test func trailingSlashGlobMeansFoldersOnly() {
        #expect(pass("*/", "docs/"))
        #expect(!pass("*/", "Makefile"))
        #expect(pass("doc*", "docs/"))                          // the folder's name, not its slash
    }
}

@Suite struct FileMarksTests {
    let files = ["Makefile", "PRODUCT.pdf", "PRODUCT.png", "README.md", "docs/SHOWCASE.pdf", "docs/SHOWCASE.png"].map {
        ScreenFile(display: $0, path: "/r/" + $0)
    }

    @Test func selectAllWhileFilteredMarksOnlyWhatIsShown() {
        var m = FileMarks(files)
        m.query = "*.png"
        m.toggleAllShown()
        #expect(m.markedFiles.map(\.display) == ["PRODUCT.png", "docs/SHOWCASE.png"])
        m.query = ""
        #expect(m.markedFiles.count == 2)   // nothing that was hidden got marked
    }

    @Test func selectAllSkipsAFolderWhoseFilesAreShownToo() {
        // `cd up && ls`: the folder row and its 4 files. Marking all of them uploaded every file twice (audit 03).
        var rows = [ScreenFile(display: "/r/up/", path: "/r/up", isFolder: true)]
        rows += ["a.txt", "b.txt"].map { ScreenFile(display: $0, path: "/r/up/" + $0) }
        rows.append(ScreenFile(display: "/r/other/", path: "/r/other", isFolder: true))
        var m = FileMarks(rows)
        m.toggleAllShown()
        #expect(m.markedFiles.map(\.path) == ["/r/up/a.txt", "/r/up/b.txt", "/r/other"])   // /r/up has its files marked; /r/other has none shown
        m.toggleAllShown()
        #expect(m.markedFiles.isEmpty)
        var lone = FileMarks([ScreenFile(display: "/r/up/", path: "/r/up", isFolder: true)])
        lone.toggleAllShown()
        #expect(lone.markedFiles.count == 1)   // nothing inside it shown: the folder itself is the choice
    }

    @Test func selectAllAgainUnmarksOnlyWhatIsShownAndKeepsHiddenMarks() {
        var m = FileMarks(files)
        m.toggleCurrent()                   // Makefile
        m.query = "*.png"
        m.toggleAllShown()
        m.toggleAllShown()                  // all shown were marked: unmark just those
        #expect(m.markedFiles.map(\.display) == ["Makefile"])
        #expect(m.hiddenMarkedCount == 1)
    }

    @Test func selectAllWithSomeShownAlreadyMarkedMarksTheRest() {
        var m = FileMarks(files)
        m.query = "pdf"
        m.toggleCurrent(advance: 0)          // PRODUCT.pdf
        m.toggleAllShown()
        #expect(Set(m.markedFiles.map(\.display)) == ["PRODUCT.pdf", "docs/SHOWCASE.pdf"])
    }

    @Test func markingUnderAFilterMarksTheRowShownNotTheUnfilteredRow() {
        var m = FileMarks(files)
        m.query = "docs"
        m.move(.moveDown)                    // row 1 shown = docs/SHOWCASE.png (row 1 unfiltered = PRODUCT.pdf)
        m.toggleCurrent()
        #expect(m.markedFiles.map(\.display) == ["docs/SHOWCASE.png"])
    }

    @Test func marksSurviveFilterChangesAndTheCursorFollowsItsFile() {
        var m = FileMarks(files)
        m.move(.moveDown); m.move(.moveDown) // PRODUCT.png
        m.toggleCurrent(advance: 0)
        m.query = "png"
        #expect(m.current?.display == "PRODUCT.png")
        m.query = "pdf"                      // PRODUCT.png is hidden: cursor goes to the top, mark stays
        #expect(m.cursor == 0)
        #expect(m.markedFiles.map(\.display) == ["PRODUCT.png"])
        #expect(m.hiddenMarkedCount == 1)
    }

    @Test func markAndAdvanceStopsAtTheLastRow() {
        var m = FileMarks(files)
        m.move(.jumpLast)
        m.toggleCurrent()
        #expect(m.cursor == files.count - 1)
        m.toggleCurrent()                    // second Space on the last row unmarks it, still there
        #expect(m.marked.isEmpty)
    }

    @Test func nothingShownIsSafe() {
        var m = FileMarks(files)
        m.query = "zzz"
        #expect(m.shown.isEmpty && m.current == nil)
        m.toggleCurrent()
        m.toggleAllShown()
        let moved = m.move(.moveDown)
        #expect(!moved)
        #expect(m.marked.isEmpty)
    }

    @Test func duplicatePathsAreOneRow() {
        let m = FileMarks([ScreenFile(display: "Makefile", path: "/r/Makefile"), ScreenFile(display: "./Makefile", path: "/r/Makefile")])
        #expect(m.files.count == 1)
    }

    @Test func markOrderIsTheOrderOfMarking() {
        var m = FileMarks(files)
        m.move(.jumpLast); m.toggleCurrent(advance: 0)
        m.move(.jumpFirst); m.toggleCurrent(advance: 0)
        #expect(m.markedFiles.map(\.display) == ["docs/SHOWCASE.png", "Makefile"])
    }
}

@Suite struct FileSetStoreTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func item(_ p: String, host: String? = nil) -> FileSetItem { FileSetItem(path: p, host: host, added: t0) }

    @Test func addMakesTheSetCurrentAndSkipsWhatItHas() {
        var s = FileSetStore()
        #expect(s.add([item("/a"), item("/b")], to: "q4") == 2)
        #expect(s.add([item("/b"), item("/c"), item("/b", host: "box")], to: "q4") == 2)
        #expect(s.set(named: "q4")?.items.map(\.id) == ["/a", "/b", "/c", "box:/b"])
        #expect(s.current == "q4")
    }

    @Test func removeTakesOutOnlyThoseAndUndoPutsThemBack() {
        var s = FileSetStore()
        s.add([item("/a"), item("/b"), item("/c")], to: "q4")
        let gone = s.remove(["/b"], from: "q4")
        #expect(s.set(named: "q4")?.items.map(\.path) == ["/a", "/c"])
        s.restore(gone, to: "q4", at: [1])
        #expect(s.set(named: "q4")?.items.map(\.path) == ["/a", "/b", "/c"])
    }

    @Test func deleteKeepsOtherSetsAndMovesCurrent() {
        var s = FileSetStore()
        s.add([item("/a")], to: "one")
        s.add([item("/b")], to: "two")
        let d = s.delete("two")
        #expect(s.sets.map(\.name) == ["one"] && s.current == "one")
        s.undelete(d!.set, at: d!.index)
        #expect(s.sets.map(\.name) == ["two", "one"])
    }

    @Test func previewCountsNewAndAlreadyBeforeSaving() {
        var s = FileSetStore()
        s.add([item("/a"), item("/b")], to: "q4")
        let marks = [item("/a"), item("/c"), item("/c"), item("/b", host: "box")]   // /c twice = once
        #expect(s.preview(marks, into: "q4") == (new: 2, already: 1))
        #expect(s.preview(marks, into: "brand new") == (new: 3, already: 0))
        #expect(s.preview([item("/a"), item("/b")], into: "q4") == (new: 0, already: 2))
        // saving the same marks twice adds nothing the second time
        #expect(s.add(marks, to: "q4") == 2)
        #expect(s.add(marks, to: "q4") == 0)
        #expect(s.set(named: "q4")?.items.count == 4)
    }

    @Test func renameRefusesATakenName() {
        var s = FileSetStore()
        s.add([item("/a")], to: "one")
        s.add([item("/b")], to: "two")
        let taken = s.rename("one", to: "two")
        #expect(!taken)
        let renamed = s.rename("one", to: "uno")
        #expect(renamed && s.set(named: "uno") != nil && s.current == "two")
    }

    @Test func namesAreCleaned() {
        #expect(FileSetStore.clean("  q4/review: final ") == "q4-review- final")
        #expect(FileSetStore.clean("   ") == "files")
    }

    @Test func saveAndLoadRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sets-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var s = FileSetStore()
        s.add([item("/a"), item("~/x", host: "box")], to: "q4", now: t0)
        try s.save(to: url)
        #expect(FileSetStore.load(from: url) == s)
        #expect(FileSetStore.load(from: url.appendingPathExtension("missing")) == FileSetStore())
    }

    @Test func itemFolderShowsHomeAsTilde() {
        #expect(FileSetItem(path: "/Users/me/src/lens/Makefile").folder(home: "/Users/me") == "~/src/lens")
        #expect(FileSetItem(path: "~/logs/a.log", host: "box").folder(home: "/Users/me") == "box:~/logs")
    }

    @Test func zipNamesNeverCollide() {
        let items = ["/u/lens/Makefile", "/u/lens/PRODUCT.pdf", "/u/twigly/Makefile", "/v/twigly/Makefile", "/w/a/README"].map { item($0) }
        #expect(FileSetZip.names(items, layout: .flat) == ["Makefile", "PRODUCT.pdf", "Makefile (twigly)", "Makefile (twigly 2)", "README"])
        #expect(FileSetZip.names(items, layout: .folders) == ["lens/Makefile", "lens/PRODUCT.pdf", "twigly/Makefile", "twigly 2/Makefile", "a/README"])
        #expect(FileSetZip.names([item("/a/x.pdf"), item("/b/x.pdf")], layout: .flat) == ["x.pdf", "x (b).pdf"])
    }

    @Test func markFilesRowLeadsTheTerminalPalette() {
        var c = AppContext()
        c.bundleID = "com.mitchellh.ghostty"
        c.terminalRecent = "~/src/lens ❯ ls\nMakefile README.md"
        c.refreshEntities(home: "/Users/me", fileExists: { $0.hasPrefix("/Users/me/src/lens/") }, isFolder: { _ in false })
        #expect(c.capabilities.contains(AppContext.screenFilesCapability))
        let rows = ActionMatcher.items(ActionConfig.load(user: nil).actions, for: c) { _ in true }.map(\.action.id)
        #expect(rows.first == "terminal-mark-files")   // the upload row is the SSH tab's now
    }

    @Test func noMarkRowWhenTheScreenShowsNoFiles() {
        var c = AppContext()
        c.bundleID = "com.mitchellh.ghostty"
        c.terminalRecent = "~/src/lens ❯ echo hi\nhi"
        c.refreshEntities(home: "/Users/me", fileExists: { _ in false }, isFolder: { _ in false })
        #expect(!ActionMatcher.items(ActionConfig.load(user: nil).actions, for: c).contains { $0.action.id == "terminal-mark-files" })
    }

    @Test func outlookWebInboxWithoutAReadableURLStillOffersAttach() {
        // the bug: Chrome showed "Mail - Daniel Baker - Outlook" with no AXURL, so no email row matched
        var c = AppContext()
        c.bundleID = "com.google.Chrome"
        c.url = DefaultActions.webmailURL(fromTitle: "Mail - Daniel Baker - Outlook - Google Chrome")
        c.capabilities.append(AppContext.fileSetsCapability)
        #expect(ActionMatcher.items(ActionConfig.load(user: nil).actions, for: c).map(\.action.id).contains("email-file-set"))
        #expect(DefaultActions.webmailURL(fromTitle: "Inbox (3) - me@gmail.com - Gmail") == "https://mail.google.com/mail/")
        #expect(DefaultActions.webmailURL(fromTitle: "Outlooks for 2027 - news") == nil)
        #expect(DefaultActions.webmailURL(fromTitle: nil) == nil)
    }

    @Test func oneUploadRowAndNoOldOnes() {
        let ids = Set(ActionConfig.load(user: nil).actions.map(\.id))
        #expect(!ids.contains("terminal-scp-up"), "SCP local → remote is a row of the SSH tab (SSHRows)")
        #expect(SSHRows.actions.contains { $0.id == "terminal-scp-up" })
        #expect(!ids.contains("path-scp-up") && !ids.contains("terminal-scp-set"))
    }

    @Test func browserOffersDragASetOnAnyPageButWebmail() {
        let actions = ActionConfig.load(user: nil).actions
        var c = AppContext()
        c.bundleID = "com.google.Chrome"
        c.url = "https://jira.example.com/browse/ABC-1"
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "browser-file-set" })   // no sets yet
        c.capabilities.append(AppContext.fileSetsCapability)
        #expect(ActionMatcher.items(actions, for: c).contains { $0.action.id == "browser-file-set" })
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "email-file-set" })
        c.url = nil   // a page Chrome gives no URL for still gets it
        #expect(ActionMatcher.items(actions, for: c).contains { $0.action.id == "browser-file-set" })
        c.url = "https://mail.google.com/mail/u/0/#inbox"   // webmail: the email row only, never both
        let ids = ActionMatcher.items(actions, for: c).map(\.action.id)
        #expect(ids.contains("email-file-set") && !ids.contains("browser-file-set"))
        c.bundleID = "com.microsoft.Outlook"
        c.url = nil
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "browser-file-set" })
    }

    @Test func attachSetRowOnlyWhenThereAreSets() {
        var c = AppContext()
        c.bundleID = "com.microsoft.Outlook"
        let actions = ActionConfig.load(user: nil).actions
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "email-file-set" })
        c.capabilities.append("file-sets")
        #expect(ActionMatcher.items(actions, for: c).contains { $0.action.id == "email-file-set" })
    }
}

@Suite("FileSetStore · untitled name")
struct FileSetUntitledNameTests {
    @Test func untitledNamesNeverClash() {
        var s = FileSetStore()
        #expect(s.untitledName() == "Untitled set")
        s.add([], to: "Untitled set")
        #expect(s.untitledName() == "Untitled set 2")
        s.add([], to: "Untitled set 2")
        #expect(s.untitledName() == "Untitled set 3")
    }
}

@Suite("FileSetMenu · one menu for palette and window")
struct FileSetMenuTests {
    let files = [FileSetItem(path: "/a/Makefile"), FileSetItem(path: "/a/notes.pdf"), FileSetItem(path: "/a/docs", isFolder: true)]
    func titles(_ e: [FileSetMenu.Entry]) -> [String] { e.filter { !$0.isSeparator }.map(\.title) }

    @Test func wholeSetHasRenameAndDeleteInOrder() {
        let e = FileSetMenu.entries(set: "proj 2", all: files, chosen: [], present: 3)
        #expect(titles(e) == ["Copy All 3 Items", "Copy Paths", "Show in Finder", "Upload Set to Server…", "Zip Set",
                              "Rename “proj 2”…", "Delete Set “proj 2”…"])
        #expect(e.first { $0.title == "Zip Set" }?.submenu.map(\.title) == ["Flat", "Keep Folders"])
    }

    @Test func serverItemsOfferDownloadOnlyWhenThereAreSome() {
        // UI audit F14: host:path items can't be copied or zipped from this Mac, they download to ~/Downloads
        let mixed = files + [FileSetItem(path: "/srv/a.log", host: "media"), FileSetItem(path: "/srv/b.log", host: "media")]
        let e = FileSetMenu.entries(set: "logs", all: mixed, chosen: [], present: 3)
        #expect(titles(e).contains("Download 2 Server Files…"))
        #expect(titles(e).firstIndex(of: "Download 2 Server Files…")! == titles(e).firstIndex(of: "Upload Set to Server…")! + 1)
        let one = FileSetMenu.entries(set: "logs", all: mixed, chosen: [mixed[3]], present: 0)
        #expect(titles(one).contains("Download Server File…"))
        #expect(!titles(FileSetMenu.entries(set: "proj", all: files, chosen: [], present: 3)).contains { $0.hasPrefix("Download") })
    }

    @Test func someItemsHaveRemoveAndTrashInTheSameOrder() {
        let e = FileSetMenu.entries(set: "proj", all: files, chosen: Array(files.prefix(2)), present: 2)
        #expect(titles(e) == ["Copy 2 Files", "Copy Paths", "Show in Finder", "Upload 2 Files to Server…", "Zip 2 Files",
                              "Remove 2 Files from Set", "Move 2 Files to Trash…"])
    }

    @Test func aFolderIsNeverAFile() {
        let e = FileSetMenu.entries(set: "proj", all: files, chosen: [files[2]], present: 1)
        #expect(titles(e).first == "Copy “docs/”")
        #expect(FileSetMenu.noun([files[2]], plural: false) == "Folder")
        #expect(FileSetMenu.noun(files, plural: true) == "Items")
    }

    @Test func allChosenIsTheWholeSet() {
        #expect(FileSetMenu.isWholeSet(all: files, chosen: files))
        #expect(!FileSetMenu.isWholeSet(all: files, chosen: [files[0]]))
    }

    @Test func nothingPresentDisablesWhatNeedsFiles() {
        let e = FileSetMenu.entries(set: "s", all: files, chosen: [], present: 0)
        #expect(e.first { $0.command == .copy }?.enabled == false)
        #expect(e.first { $0.command == .copyPaths }?.enabled == true)
        #expect(e.first { $0.command == .rename }?.enabled == true)
    }
}

@Suite("KeptMarks · marks kept per folder for the session (UI audit F2)") struct KeptMarksTests {
    let files = ["a.txt", "b.pdf", "c.png"].map { ScreenFile(display: $0, path: "/w/\($0)", source: "ls") }

    @Test func reopeningTheSameFolderRestoresTheMarks() {
        var kept = KeptMarks()
        var m = FileMarks(files)
        m.toggleCurrent(); m.toggleCurrent()   // a.txt, b.pdf
        kept.keep(m, folder: "/w")
        var again = FileMarks(files)
        #expect(kept.restore(into: &again, folder: "/w") == 2)
        #expect(again.marked == ["/w/a.txt", "/w/b.pdf"])
        var other = FileMarks(files)
        #expect(kept.restore(into: &other, folder: "/elsewhere") == 0)
        #expect(kept.restore(into: &other, folder: "srv:/w") == 0)   // host:folder is another folder
    }

    @Test func savingClearsAndUnmarkingForgets() {
        var kept = KeptMarks()
        var m = FileMarks(files)
        m.toggleCurrent()
        kept.keep(m, folder: "/w")
        kept.clear(folder: "/w")
        #expect(kept.ids(folder: "/w").isEmpty)
        kept.keep(m, folder: "/w")
        m.clearMarks()
        kept.keep(m, folder: "/w")
        #expect(kept.ids(folder: "/w").isEmpty)
        kept.keep(m, folder: nil)   // no folder known: nothing kept
        #expect(kept == KeptMarks())
    }

    @Test func marksOfFilesScrolledAwayStayKept() {
        var kept = KeptMarks()
        var m = FileMarks(files)
        m.toggleCurrent()   // a.txt
        kept.keep(m, folder: "/w")
        var later = FileMarks(Array(files.dropFirst()))   // a.txt scrolled off the screen
        #expect(kept.restore(into: &later, folder: "/w") == 0)
        later.toggleCurrent()   // b.pdf
        kept.keep(later, folder: "/w")
        #expect(Set(kept.ids(folder: "/w")) == ["/w/a.txt", "/w/b.pdf"])
    }
}
