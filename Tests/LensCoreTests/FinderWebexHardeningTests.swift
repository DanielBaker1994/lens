import Foundation
import Testing
@testable import LensCore

// MARK: Recent files

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func file(_ path: String, daysAgo: Double = 1, size: Int = 1000) -> RecentFiles.Candidate {
    .init(url: URL(fileURLWithPath: path), modified: now.addingTimeInterval(-daysAgo * 86400), size: size)
}

@Suite struct RecentFilesTests {
    @Test func junkNames() {
        for n in [".DS_Store", ".localized", "~$Budget.xlsx", ".~lock.a.odt#", "a.crdownload", "a.DOWNLOAD", "b.part", "c.tmp", ""] {
            #expect(RecentFiles.isJunkName(n), "\(n)")
        }
        for n in ["report.pdf", "my.part.pdf", "tmp.txt", "a~$b.doc", "Résumé (1).docx"] { #expect(!RecentFiles.isJunkName(n), "\(n)") }
    }

    @Test func hiddenFolderBelowRootOnly() {
        let root = URL(fileURLWithPath: "/Users/me")
        #expect(RecentFiles.isJunk(URL(fileURLWithPath: "/Users/me/Documents/.git/config"), root: root))
        #expect(!RecentFiles.isJunk(URL(fileURLWithPath: "/Users/me/Documents/a.pdf"), root: root))
        // a dot folder above the root is not the file's fault
        #expect(!RecentFiles.isJunk(URL(fileURLWithPath: "/Users/.me/Documents/a.pdf"), root: URL(fileURLWithPath: "/Users/.me")))
    }

    @Test func cutoffIsConfigurable() {
        let fs = [file("/h/Downloads/new.pdf", daysAgo: 13.9), file("/h/Downloads/old.pdf", daysAgo: 14.1), file("/h/Downloads/mid.pdf", daysAgo: 3)]
        #expect(RecentFiles.pick(fs, now: now).map(\.url.lastPathComponent) == ["mid.pdf", "new.pdf"])
        #expect(RecentFiles.pick(fs, now: now, maxAge: 5 * 86400).map(\.url.lastPathComponent) == ["mid.pdf"])
        #expect(RecentFiles.pick(fs, now: now, maxAge: 0).isEmpty)
    }

    @Test func dropsJunkAndEmptyFiles() {
        let fs = [file("/h/Downloads/.DS_Store"), file("/h/Documents/~$a.docx"), file("/h/Downloads/x.crdownload"),
                  file("/h/Downloads/empty.pdf", size: 0), file("/h/Desktop/.hidden/a.pdf"), file("/h/Desktop/ok.pdf")]
        #expect(RecentFiles.pick(fs, now: now, root: URL(fileURLWithPath: "/h")).map(\.url.lastPathComponent) == ["ok.pdf"])
    }

    @Test func newestFirstDedupedCapped() {
        let fs = [file("/h/Downloads/a.pdf", daysAgo: 2), file("/h/Downloads/b.pdf", daysAgo: 1),
                  file("/h/Downloads/../Downloads/a.pdf", daysAgo: 2), file("/h/Desktop/c.pdf", daysAgo: 3)]
        let all = RecentFiles.pick(fs, now: now)
        #expect(all.map(\.url.lastPathComponent) == ["b.pdf", "a.pdf", "c.pdf"])
        #expect(RecentFiles.pick(fs, now: now, limit: 2).count == 2)
        #expect(RecentFiles.pick(fs, now: now, limit: 0).isEmpty)
        #expect(RecentFiles.pick(fs, now: now, limit: -3).isEmpty)
    }

    @Test func tiesBreakByPathAndFutureDatesAreKept() {
        let fs = [file("/h/b.pdf", daysAgo: 1), file("/h/a.pdf", daysAgo: 1), file("/h/future.pdf", daysAgo: -1)]
        #expect(RecentFiles.pick(fs, now: now).map(\.url.lastPathComponent) == ["future.pdf", "a.pdf", "b.pdf"])
    }

    @Test func ageAndSize() {
        #expect(RecentFiles.age(now, now: now) == "just now")
        #expect(RecentFiles.age(now.addingTimeInterval(60), now: now) == "just now")   // clock skew
        #expect(RecentFiles.age(now.addingTimeInterval(-300), now: now) == "5 min ago")
        #expect(RecentFiles.age(now.addingTimeInterval(-7200), now: now) == "2 h ago")
        #expect(RecentFiles.age(now.addingTimeInterval(-90_000), now: now) == "yesterday")
        #expect(RecentFiles.age(now.addingTimeInterval(-5 * 86400), now: now) == "5 days ago")
        #expect(RecentFiles.compactSize(532) == "532 B")
        #expect(RecentFiles.compactSize(1000) == "1.0 KB")
        #expect(RecentFiles.compactSize(48_000) == "48 KB")
        #expect(RecentFiles.compactSize(2_400_000) == "2.4 MB")
        #expect(RecentFiles.compactSize(999_999) == "1.0 MB")
        #expect(RecentFiles.compactSize(3_000_000_000) == "3.0 GB")
    }

    @Test func subtitle() {
        let f = file("/Users/me/Downloads/Q3 Report.pdf", daysAgo: 2, size: 2_400_000)
        #expect(RecentFiles.subtitle(f, now: now) == "2 days ago · Downloads · 2.4 MB")
    }
}

// MARK: ssh.ini

@Suite struct SSHINIHardeningTests {
    @Test func inlineCommentsAndCRLF() {
        let ini = SSHServersINI.parse("[hosts]\r\nmediaserver # main\r\npve-226 ; lab\r\n\r\n[mediaserver] # folders\r\n/srv/media   # big\r\n/root/scripts\r\n")
        #expect(ini.hosts == ["mediaserver", "pve-226"])
        #expect(ini.paths["mediaserver"] == ["/srv/media", "/root/scripts"])
    }

    @Test func duplicatesAreNormalized() {
        let ini = SSHServersINI.parse("[hosts]\nBox\n  box  \nBOX\n[Box]\n/srv/a\n/srv/a/\n  /srv/a  \n[box]\n/srv/b\n")
        #expect(ini.hosts == ["Box"])
        #expect(ini.paths == ["Box": ["/srv/a", "/srv/b"]])
    }

    @Test func malformedHeadersDoNotLeakLinesIntoThePreviousSection() {
        let ini = SSHServersINI.parse("[hosts]\nalpha\n[broken\nbeta\n[]\ngamma\n[ok]\n/x\n")
        #expect(ini.hosts == ["alpha", "ok"])
        #expect(ini.paths == ["ok": ["/x"]])
    }

    @Test func pathsWithSpacesEqualsAndTilde() {
        let ini = SSHServersINI.parse("[h]\n/srv/my files\n\"/srv/quoted dir/\"\n~/Documents/\n~/\n/srv/a=b\npath = /srv/keyed\n/\n")
        #expect(ini.paths["h"] == ["/srv/my files", "/srv/quoted dir", "~/Documents", "~", "/srv/a=b", "/srv/keyed", "/"])
    }

    @Test func linesBeforeAnySectionAreIgnored() {
        #expect(SSHServersINI.parse("stray\n[hosts]\nreal\n") == SSHServersINI(hosts: ["real"], paths: [:]))
        #expect(SSHServersINI.parse("") == SSHServersINI())
    }

    @Test func choices() {
        #expect(SSHChoices.hosts(active: "PVE", configured: ["pve", "box"], recent: ["Box "], sshConfig: ["", "new"]) == ["PVE", "box", "new"])
        #expect(SSHChoices.dirs(recent: ["/srv/x/"], configured: ["/srv/x", "/srv/y", ""]) == ["/srv/x", "/srv/y", "~"])
    }

    @Test func sshConfigSkipsWildcardsAndNegations() {
        let cfg = "Host *\nHost *.prod\nHost !bastion web db\nHost  api?\nHost=eq\nHostName example.com\n# Host commented\nHost web\n"
        #expect(SSHHosts.list(configText: cfg, read: { _ in nil }) == ["web", "db", "eq"])
    }

    @Test func sshConfigCRLFAndIncludes() {
        let files = ["/h/.ssh/extra": "Host inc1\r\nHost inc2\r\n"]
        let cfg = "Include extra\r\nHost main # primary server\r\n"
        #expect(SSHHosts.list(configText: cfg, home: "/h", read: { files[$0] }, expand: { [$0] }) == ["inc1", "inc2", "main"])
    }
}

// MARK: Entities

@Suite struct EntityHardeningTests {
    private func values(_ t: String, _ k: EntityKind? = nil) -> [String] {
        Entities.detect(t).filter { k == nil || $0.kind == k }.map(\.value)
    }

    @Test func jiraKeys() {
        #expect(values("fix PAY-12, and ABC2-3456.", .jira) == ["PAY-12", "ABC2-3456"])
        for bad in ["UTF-8", "ISO-8601", "SHA-256", "PAY-0", "PAY-012", "pay-12", "XPAY-12345678", "A-1", "COVID-19"] {
            #expect(values("see \(bad) now", .jira).isEmpty, "\(bad)")
        }
        #expect(values("PAY-12/PAY-13", .jira) == ["PAY-12", "PAY-13"])
    }

    @Test func jiraKeyInsidePathOrURLIsNotSeparate() {
        #expect(values("https://x.atlassian.net/browse/PAY-12") == ["https://x.atlassian.net/browse/PAY-12"])
        #expect(values("/Users/me/PAY-12/notes.txt") == ["/Users/me/PAY-12/notes.txt"])
    }

    @Test func plainAndUnicodePaths() {
        #expect(values("open /Users/me/Résumé/日本語.pdf.", .path) == ["/Users/me/Résumé/日本語.pdf"])
        #expect(values("in ~/src/lens, then", .path) == ["~/src/lens"])
        #expect(values("(/Users/me/a.pdf)", .path) == ["/Users/me/a.pdf"])
    }

    @Test func quotedAndEscapedPathsKeepSpacesAndParens() {
        #expect(values(#"cp "/Users/me/Q3 Report (final).pdf" x"#, .path) == ["/Users/me/Q3 Report (final).pdf"])
        #expect(values("see '~/My Docs/a b.txt'", .path) == ["~/My Docs/a b.txt"])
        #expect(values(#"ls /Users/me/My\ Docs/a.txt"#, .path) == ["/Users/me/My Docs/a.txt"])
    }

    @Test func notPaths() {
        for t in ["and/or", "either/or maybe", "a 50/50 split", "/single", "http://x.com/a/b", "12/05/2026", "\"and/or\"", "\"/single\""] {
            #expect(values(t, .path).isEmpty, "\(t)")
        }
    }

    @Test func urlsAreWholeAndExcludeTrailingPunctuation() {
        #expect(values("(see https://a.com/x/y?q=1).") == ["https://a.com/x/y?q=1"])
        #expect(values("go to \"https://a.com/p q\"", .url) == ["https://a.com/p"])
        #expect(values("mail me@x.com or https://x.com/me@x.com") == ["me@x.com", "https://x.com/me@x.com"])
        #expect(values("https://a.com/Users/me/x", .path).isEmpty)
    }

    @Test func uncAndTargets() {
        #expect(values(#"\\srv\share\My Docs"#, .path) == [#"\\srv\share\My"#])
        #expect(Entity(.path, #"\\srv\share\a b"#).target == "smb://srv/share/a%20b")
        #expect(Entity(.path, "/a b/c").target == "/a b/c")
    }
}
