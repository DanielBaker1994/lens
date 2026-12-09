import Foundation
import Testing
@testable import LensCore

@Suite struct PathDisplayTests {
    let home = "/Users/danielbaker"

    /// no "…" glued to a partial folder name: every component in the result is a whole component of `path`
    func wholeComponents(_ shown: String, of path: String, sep: Character = "/") -> Bool {
        let real = Set(path.split(separator: sep).map(String.init) + ["~"])
        return shown.split(separator: sep).allSatisfy { $0 == "…" || real.contains(String($0)) }
    }

    @Test func screenshotPathsSplitIntoNameAndHomeFolder() {
        let a = PathDisplay("/Users/danielbaker/Library/LaunchAgents/dev.danielbaker.lens.plist", home: home)
        #expect(a.name == "dev.danielbaker.lens.plist")
        #expect(a.directory == "~/Library/LaunchAgents")
        #expect(a.full == "~/Library/LaunchAgents/dev.danielbaker.lens.plist")

        let b = PathDisplay("/Users/danielbaker/Library/Caches/LensBuild/Lens.zip", home: home)
        #expect(b.name == "Lens.zip")
        #expect(b.directory == "~/Library/Caches/LensBuild")
    }

    @Test func deepFolderShortenedOnComponentBoundaries() {
        let p = "/Users/danielbaker/Library/Caches/LensBuild/Lens.app/Contents/Resources/setup.sh"
        let d = PathDisplay(p, home: home, budget: 36)
        #expect(d.name == "setup.sh")
        #expect(d.directory == "~/…/Lens.app/Contents/Resources")
        #expect(wholeComponents(d.directory, of: p))
        #expect(!d.directory.contains("ns/") && !d.directory.contains("baker/"))
    }

    @Test func shortenKeepsAnchorThenDropsIt() {
        #expect(PathDisplay.shorten("~/a/b/c", budget: 40) == "~/a/b/c")
        #expect(PathDisplay.shorten("/var/lib/docker/overlay2/abcdef/merged/etc", budget: 24) == "/var/…/abcdef/merged/etc")
        #expect(PathDisplay.shorten("/var/lib/docker/overlay2/abcdef/merged/etc", budget: 20) == "/var/…/merged/etc")
        #expect(PathDisplay.shorten("~/Library/Caches/LensBuild/Lens.app/Contents/Resources", budget: 22) == "~/…/Contents/Resources")
        // anchor too long to keep: drop it, keep whole trailing folders
        #expect(PathDisplay.shorten("/VeryLongVolumeName/x/Contents/Resources", budget: 24) == "…/x/Contents/Resources")
        #expect(PathDisplay.shorten("/VeryLongVolumeName/x/Contents/Resources", budget: 20) == "…/Contents/Resources")
        // a single last folder over budget stays whole (the row truncates it, never this helper)
        #expect(PathDisplay.shorten("~/a/SomeExtremelyLongFolderName", budget: 10) == "…/SomeExtremelyLongFolderName")
        // one component: nothing to shorten
        #expect(PathDisplay.shorten("SomeExtremelyLongFolderName", budget: 5) == "SomeExtremelyLongFolderName")
    }

    @Test func shortenNeverCutsMidWordAtAnyBudget() {
        let dirs = ["~/Library/Caches/LensBuild/Lens.app/Contents/Resources",
                    "/var/log/nginx/sites/production/archive/2026",
                    "relative/folder/with many words/and spaces/inside"]
        for dir in dirs {
            for budget in 1...60 {
                let s = PathDisplay.shorten(dir, budget: budget)
                #expect(wholeComponents(s, of: dir), "\(dir) @\(budget) → \(s)")
                #expect(s.split(separator: "/").last.map(String.init) == dir.split(separator: "/").last.map(String.init))
            }
        }
    }

    @Test func rootsAndShortPaths() {
        let hosts = PathDisplay("/etc/hosts", home: home)
        #expect(hosts.name == "hosts" && hosts.directory == "/etc")
        let top = PathDisplay("/etc", home: home)
        #expect(top.name == "etc" && top.directory == "/")
        let root = PathDisplay("/", home: home)
        #expect(root.name == "/" && root.directory == "")
        let homeDir = PathDisplay("/Users/danielbaker/", home: home)
        #expect(homeDir.name == "~" && homeDir.directory == "")
        let tilde = PathDisplay("~", home: home)
        #expect(tilde.name == "~" && tilde.directory == "")
        let bare = PathDisplay("setup.sh", home: home)
        #expect(bare.name == "setup.sh" && bare.directory == "")
    }

    @Test func trailingSlashFolderShowsFolderName() {
        let d = PathDisplay("/Users/danielbaker/Library/LaunchAgents/", home: home)
        #expect(d.name == "LaunchAgents")
        #expect(d.directory == "~/Library")
        #expect(d.full == "~/Library/LaunchAgents")
    }

    @Test func remoteAndRelativePaths() {
        let log = PathDisplay("/var/log/nginx/access.log", home: home)
        #expect(log.name == "access.log" && log.directory == "/var/log/nginx")
        let tar = PathDisplay("~/builds/v2/app.tar.gz", home: home)
        #expect(tar.name == "app.tar.gz" && tar.directory == "~/builds/v2")
        // another user's home (a server) is not abbreviated
        let other = PathDisplay("/home/deploy/app/config.yml", home: home)
        #expect(other.directory == "/home/deploy/app")
        let rel = PathDisplay("./scripts/deploy.sh", home: home)
        #expect(rel.name == "deploy.sh" && rel.directory == "./scripts")
        // a sibling folder whose name only starts like home is not abbreviated
        #expect(PathDisplay.abbreviateHome("/Users/danielbakerX/a", home: home) == "/Users/danielbakerX/a")
    }

    @Test func unicodeAndSpaces() {
        let d = PathDisplay("/Users/danielbaker/Documents/Fotos Café/日本 2026/写真 01.jpg", home: home)
        #expect(d.name == "写真 01.jpg")
        #expect(d.directory == "~/Documents/Fotos Café/日本 2026")
        let s = PathDisplay("/Users/danielbaker/Documents/Fotos Café/日本 2026/写真 01.jpg", home: home, budget: 16)
        #expect(s.directory == "~/…/日本 2026")
    }

    @Test func uncShare() {
        let d = PathDisplay(#"\\fileserver\team\reports\q3.xlsx"#, home: home)
        #expect(d.name == "q3.xlsx")
        #expect(d.directory == #"\\fileserver\team\reports"#)
    }

    @Test func compactFitsBudgetOnWholeFolders() {
        let p = "/Users/danielbaker/Library/Caches/LensBuild/Lens.app/Contents/Resources/setup.sh"
        let c = PathDisplay(p, home: home).compact(40)
        #expect(c.count <= 40)
        #expect(c.hasSuffix("/setup.sh"))
        #expect(wholeComponents(c, of: p))
        #expect(PathDisplay("/etc/hosts", home: home).compact(40) == "/etc/hosts")
        let long = String(repeating: "x", count: 60) + ".txt"
        #expect(PathDisplay("/tmp/" + long, home: home).compact(20).count == 20)
    }
}

@Suite struct PathRowTests {
    let home = "/Users/danielbaker"
    /// a single-path upload row (the built-in one is gone; the title and section logic still serve user actions)
    var up: Action { Self.upAction }
    static let upAction: Action = {
        var a = Action(id: "path-scp-up", title: "Upload {entity} to server…", run: "lens:scp-up")
        a.entity = .path; a.input = .entity; a.pathScope = .local; a.pick = "lens:ssh-hosts"
        a.keywords = ["scp", "ssh", "upload", "send", "server"]
        return a
    }()
    let down: Action = {   // a user-style per-path row (the built-in one is gone: UI audit F14)
        var a = Action(id: "my-scp-down", title: "Download {entity} from server…", run: "lens:scp-down")
        a.entity = .path; a.input = .entity; a.pathScope = .remote; a.pick = "lens:ssh-hosts"
        return a
    }()
    func item(_ a: Action, _ path: String) -> PaletteItem { PaletteItem(action: a, entity: Entity(.path, path), score: 12) }

    let paths = ["/Users/danielbaker/Library/Caches/LensBuild/Lens.app/Contents/Resources/setup.sh",
                 "/Users/danielbaker/Library/LaunchAgents/dev.danielbaker.lens.plist",
                 "/Users/danielbaker/Library/Caches/LensBuild/Lens.zip"]

    @Test func titleKeepsItsWordingButCutsOnFolders() {
        let t = up.titled(for: Entity(.path, paths[0]), home: home)
        #expect(t.hasPrefix("Upload ") && t.hasSuffix(" to server…"))
        #expect(t.contains("/Contents/Resources/setup.sh"))
        #expect(!t.contains("ns/Lens") && !t.contains("…ns/"))
        #expect(up.titled(for: Entity(.path, "/etc/hosts")) == "Upload /etc/hosts to server…")
        // non-path entities unchanged
        let jira = Action(id: "j", title: "Open Jira {entity}", run: "true")
        #expect(jira.titled(for: Entity(.jira, "ABC-123")) == "Open Jira ABC-123")
    }

    @Test func filterSearchesTheWholePath() {
        let items = paths.map { item(up, $0) }
        #expect(ActionMatcher.filter(items, query: "LaunchAgents").first?.entity?.value == paths[1])
        #expect(ActionMatcher.filter(items, query: "LensBuild").count == 2)
        #expect(ActionMatcher.filter(items, query: "setup").first?.entity?.value == paths[0])
        #expect(ActionMatcher.filter(items, query: "Users").count == 3)
        #expect(ActionMatcher.filter(items, query: "upload").count == 3)
        #expect(ActionMatcher.filter(items, query: "scp").count == 3)
        #expect(ActionMatcher.filter(items, query: "zebra").isEmpty)
        // a ~ path still matches its expanded form
        let tilde = [item(up, "~/Library/LaunchAgents/x.plist")]
        #expect(ActionMatcher.filter(tilde, query: "Users").count == 1)
    }

    @Test func headerDropsTheEntityAndEllipsis() {
        #expect(PaletteSections.header(for: item(up, paths[0])) == "Upload to server")
        #expect(PaletteSections.header(for: item(down, "/var/log/syslog")) == "Download from server")
        let plain = PaletteItem(action: Action(id: "x", title: "Fix grammar", run: "true"), entity: nil, score: 1)
        #expect(PaletteSections.header(for: plain) == nil)
    }

    @Test func groupsSameActionPathRowsUnderOneHeader() {
        let items = paths.map { item(up, $0) }
        let s = PaletteSections.build(items)
        #expect(s.count == 1)
        #expect(s[0].header == "Upload to server")
        #expect(s[0].items == items)
        // a single row still gets its header (⏎ is never ambiguous)
        #expect(PaletteSections.build([item(down, "/var/log/syslog")]).map(\.header) == ["Download from server"])
    }

    @Test func interleavedRowsRegroupStably() {
        let u1 = item(up, paths[0]), d1 = item(down, "/srv/a.log"), u2 = item(up, paths[1])
        let s = PaletteSections.build([u1, d1, u2])
        #expect(s.map(\.header) == ["Upload to server", "Download from server"])
        #expect(s.flatMap(\.items) == [u1, u2, d1])
    }

    @Test func plainRowsUnchangedAndSeparatedAfterAGroup() {
        let a = PaletteItem(action: Action(id: "a", title: "Fix grammar", run: "true"), entity: nil, score: 9)
        let b = PaletteItem(action: Action(id: "b", title: "Polish", run: "true"), entity: nil, score: 8)
        // Email-style list: one section, no header, same order (the popup height is unchanged)
        let email = PaletteSections.build([a, b])
        #expect(email.map(\.header) == [nil])
        #expect(email.flatMap(\.items) == [a, b])
        #expect(PaletteSections.headerCount(email, within: 10) == 0)
        let u = item(up, paths[2])
        let mixed = PaletteSections.build([a, u, b])
        #expect(mixed.map(\.header) == [nil, "Upload to server", "More"])
        #expect(mixed.flatMap(\.items) == [a, u, b])
        #expect(PaletteSections.headerCount(mixed, within: 10) == 2)
        #expect(PaletteSections.headerCount(mixed, within: 1) == 0)
    }
}
