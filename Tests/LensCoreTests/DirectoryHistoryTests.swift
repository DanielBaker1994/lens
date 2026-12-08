import Foundation
import Testing
@testable import LensCore

/// Pinned / frequent folders and recent files in HistoryStore, the ⌃C path copy, remote listing helpers, and the
/// "Download from <host>" palette header.
struct DirectoryHistoryTests {
    let home = "/Users/me"
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func later(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    // MARK: recording

    @Test func localTransferRecordsParentFolderAndFile() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "~/Projects/app/build.zip", now: t0, home: home)
        #expect(h.directories.count == 1)
        #expect(h.directories[0].kind == .local)
        #expect(h.directories[0].path == "/Users/me/Projects/app")
        #expect(h.directories[0].count == 1)
        #expect(h.recentFiles.map(\.path) == ["/Users/me/Projects/app/build.zip"])
    }

    @Test func repeatedTransfersBumpCountAndRecency() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "/Users/me/a/x.txt", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/b/y.txt", now: later(10), home: home)
        h.recordLocalTransfer(filePath: "/Users/me/a/z.txt", now: later(20), home: home)
        let a = h.directories.first { $0.path == "/Users/me/a" }
        #expect(a?.count == 2)
        #expect(a?.lastUsed == later(20))
        #expect(h.recentFiles.map(\.path) == ["/Users/me/a/z.txt", "/Users/me/b/y.txt", "/Users/me/a/x.txt"])
        // the same file again moves to the top without a duplicate
        h.recordLocalTransfer(filePath: "/Users/me/b/y.txt", now: later(30), home: home)
        #expect(h.recentFiles.map(\.path) == ["/Users/me/b/y.txt", "/Users/me/a/z.txt", "/Users/me/a/x.txt"])
    }

    @Test func recentFilesAreCappedAtTwenty() {
        var h = HistoryStore()
        for i in 0..<30 { h.recordLocalTransfer(filePath: "/Users/me/d/f\(i).txt", now: later(Double(i)), home: home) }
        #expect(h.recentFiles.count == 20)
        #expect(h.recentFiles.first?.path == "/Users/me/d/f29.txt")
        #expect(h.directories.first?.count == 30)
    }

    @Test func remoteFileRecordsParentFolderAndFile() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "mediaserver", remotePath: "/var/log/nginx/access.log", isDirectory: false, now: t0)
        #expect(h.directories.map(\.path) == ["/var/log/nginx"])
        #expect(h.directories[0].kind == .remote(host: "mediaserver"))
        #expect(h.recentFiles.map(\.path) == ["/var/log/nginx/access.log"])
        #expect(h.recentFiles[0].kind == .remote(host: "mediaserver"))
    }

    @Test func remoteFolderRecordsFolderOnly() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "mediaserver", remotePath: "/srv/media/", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "mediaserver", remotePath: "~", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "mediaserver", remotePath: "", isDirectory: true, now: t0)
        #expect(h.directories.map(\.path) == ["/srv/media", "~"])
        #expect(h.directories.first { $0.path == "~" }?.count == 2)
        #expect(h.recentFiles.isEmpty)
    }

    @Test func remoteParentOfHomeRelativeFile() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "box", remotePath: "~/builds/app.bin", isDirectory: false, now: t0)
        h.recordRemoteTransfer(host: "box", remotePath: "notes.txt", isDirectory: false, now: t0)
        #expect(Set(h.directories.map(\.path)) == ["~/builds", "~"])
    }

    @Test func sameFolderOnTwoHostsIsTwoEntries() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "a", remotePath: "/srv", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "b", remotePath: "/srv", isDirectory: true, now: t0)
        h.recordLocalTransfer(filePath: "/srv/x", now: t0, home: home)
        #expect(h.directories.count == 3)
        #expect(Set(h.directories.map(\.id)).count == 3)
    }

    @Test func sensitivePathsAreNeverRecorded() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "~/.ssh/id_ed25519", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/app/.env", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/certs/server.key", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/.aws/credentials", now: t0, home: home)
        h.recordRemoteTransfer(host: "box", remotePath: "~/.ssh", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "box", remotePath: "/home/me/.ssh/authorized_keys", isDirectory: false, now: t0)
        h.recordRemoteTransfer(host: "box", remotePath: "/etc/ssl/private/site.pem", isDirectory: false, now: t0)
        #expect(h.directories.isEmpty)
        #expect(h.recentFiles.isEmpty)
    }

    @Test func emptyHostIsIgnored() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: " ", remotePath: "/srv", isDirectory: true, now: t0)
        #expect(h.directories.isEmpty)
    }

    // MARK: pinning and ranking

    @Test func pinningMovesAFolderOutOfFrequent() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "/Users/me/a/x", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/b/x", now: t0, home: home)
        h.pinDirectory(kind: .local, path: "/Users/me/a/")
        #expect(h.pinnedDirectories.map(\.path) == ["/Users/me/a"])
        #expect(h.frequentDirectories(now: t0).map(\.path) == ["/Users/me/b"])
        // no duplicate entry was made by pinning an existing folder
        #expect(h.directories.count == 2)
    }

    @Test func pinningANewFolderAndUnpinningIt() {
        var h = HistoryStore()
        h.pinDirectory(kind: .remote(host: "mediaserver"), path: "/srv/media/", now: t0)
        #expect(h.pinnedDirectories.map(\.path) == ["/srv/media"])
        h.unpinDirectory(kind: .remote(host: "mediaserver"), path: "/srv/media")
        // never used: it goes away rather than showing as frequent
        #expect(h.directories.isEmpty)
    }

    @Test func unpinningAUsedFolderKeepsItAsFrequent() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "m", remotePath: "/srv", isDirectory: true, now: t0)
        let id = h.directories[0].id
        h.togglePin(id: id)
        #expect(h.pinnedDirectories.count == 1)
        #expect(h.frequentDirectories(now: t0).isEmpty)
        h.togglePin(id: id)
        #expect(h.pinnedDirectories.isEmpty)
        #expect(h.frequentDirectories(now: t0).map(\.id) == [id])
        #expect(h.directories[0].count == 1)
    }

    @Test func pinDirectoryAddsANewLocalFolderExpanded() {
        var h = HistoryStore()
        h.pinDirectory(kind: .local, path: "~/Projects/../Projects/lens/", now: t0)
        let e = try! #require(h.directories.first)
        #expect(e.kind == .local && e.path == NSHomeDirectory() + "/Projects/lens")
        #expect(e.pinned && e.count == 0 && e.lastUsed == t0)
    }

    @Test func pinDirectoryAddsANewRemoteFolderCleaned() {
        var h = HistoryStore()
        h.pinDirectory(kind: .remote(host: " media "), path: " /srv/media// ", now: t0)
        #expect(h.pinnedDirectories.map(\.id) == ["remote:media:/srv/media"])
        h.pinDirectory(kind: .remote(host: "media"), path: "~/projects", now: t0)
        #expect(h.pinnedDirectories.count == 2)
    }

    @Test func rePinningAnExistingFolderKeepsItsCount() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "m", remotePath: "/srv", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "m", remotePath: "/srv", isDirectory: true, now: t0)
        h.pinDirectory(kind: .remote(host: "m"), path: "/srv/", now: later(60))
        h.pinDirectory(kind: .remote(host: "m"), path: "/srv", now: later(30))
        #expect(h.directories.count == 1)
        #expect(h.directories[0].pinned && h.directories[0].count == 2)
        #expect(h.directories[0].lastUsed == later(60))
    }

    @Test func pinDirectorySkipsEmptyDevNullAndSecrets() {
        var h = HistoryStore()
        for p in ["", "   ", "/dev/null", "~/.ssh", "/home/me/.aws"] {
            h.pinDirectory(kind: .local, path: p, now: t0)
            h.pinDirectory(kind: .remote(host: "m"), path: p, now: t0)
        }
        h.pinDirectory(kind: .remote(host: "  "), path: "/srv", now: t0)
        #expect(h.directories.isEmpty)
    }

    @Test func pinnedSortedByRecency() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "m", remotePath: "/old", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "m", remotePath: "/new", isDirectory: true, now: later(100))
        for d in h.directories { h.togglePin(id: d.id) }
        #expect(h.pinnedDirectories.map(\.path) == ["/new", "/old"])
    }

    @Test func frequentRanksByCountAndRecency() {
        var h = HistoryStore()
        let day: TimeInterval = 86_400
        // used 5 times, 60 days ago; used 3 times today; used once today
        for _ in 0..<5 { h.recordRemoteTransfer(host: "m", remotePath: "/stale", isDirectory: true, now: t0) }
        for _ in 0..<3 { h.recordRemoteTransfer(host: "m", remotePath: "/busy", isDirectory: true, now: later(60 * day)) }
        h.recordRemoteTransfer(host: "m", remotePath: "/once", isDirectory: true, now: later(60 * day + 1))
        let now = later(60 * day + 2)
        #expect(h.frequentDirectories(now: now).map(\.path) == ["/busy", "/once", "/stale"])
        #expect(h.frequentDirectories(limit: 1, now: now).map(\.path) == ["/busy"])
        // equal counts at the same age: the more recent one first
        var g = HistoryStore()
        g.recordRemoteTransfer(host: "m", remotePath: "/a", isDirectory: true, now: t0)
        g.recordRemoteTransfer(host: "m", remotePath: "/b", isDirectory: true, now: t0.addingTimeInterval(1))
        #expect(g.frequentDirectories(now: t0.addingTimeInterval(1)).first?.path == "/b")
    }

    @Test func unpinnedFoldersAreCapped() {
        var h = HistoryStore()
        h.pinDirectory(kind: .local, path: "/Users/me/keep", now: t0)
        for i in 0..<(HistoryStore.directoriesLimit + 10) {
            h.recordRemoteTransfer(host: "m", remotePath: "/d\(i)", isDirectory: true, now: later(Double(i)))
        }
        #expect(h.directories.filter { !$0.pinned }.count == HistoryStore.directoriesLimit)
        #expect(h.pinnedDirectories.map(\.path) == ["/Users/me/keep"])
    }

    @Test func savedRemoteDirectoriesArePinnedThenFrequentAndRemoteOnly() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "/Users/me/a/x", now: t0, home: home)
        h.recordRemoteTransfer(host: "m", remotePath: "/frequent", isDirectory: true, now: t0)
        h.pinDirectory(kind: .remote(host: "m"), path: "/pinned", now: t0)
        #expect(h.savedRemoteDirectories(now: t0).map(\.path) == ["/pinned", "/frequent"])
        #expect(HistoryStore().savedRemoteDirectories().isEmpty)
    }

    // MARK: saved + ssh.ini folders ("Download from saved folder…")

    func ids(_ entries: [DirectoryEntry]) -> [String] { entries.map { "\($0.kind.host ?? ""):\($0.path)" } }

    @Test func mergedRemoteDirectoriesArePinnedThenFrequentThenSSHINI() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "media", remotePath: "/frequent", isDirectory: true, now: t0)
        h.pinDirectory(kind: .remote(host: "pve"), path: "/pinned", now: t0)
        let ini = SSHServersINI.parse("""
        [hosts]
        pve
        [media]
        /srv/media
        [pve]
        /etc/pve
        """)
        let merged = HistoryStore.mergedRemoteDirectories(saved: h.savedRemoteDirectories(now: t0), configured: ini)
        // ssh.ini hosts in file order: [hosts] first (pve), then sections (media)
        #expect(ids(merged) == ["pve:/pinned", "media:/frequent", "pve:/etc/pve", "media:/srv/media"])
        #expect(merged[0].pinned && merged[1].count == 1)
        #expect(merged[2...].allSatisfy { !$0.pinned && $0.count == 0 })
    }

    @Test func mergedRemoteDirectoriesListUnorderedHostsSortedAfterListedOnes() {
        let ini = SSHServersINI(hosts: ["b"], paths: ["z": ["/z"], "a": ["/a"], "b": ["/b"]])
        #expect(ids(HistoryStore.mergedRemoteDirectories(saved: [], configured: ini)) == ["b:/b", "a:/a", "z:/z"])
    }

    @Test func mergedRemoteDirectoriesKeepTheSavedEntryForAFolderInBoth() {
        var h = HistoryStore()
        h.recordRemoteTransfer(host: "media", remotePath: "/srv/media/", isDirectory: true, now: t0)
        h.recordRemoteTransfer(host: "media", remotePath: "/srv/media", isDirectory: true, now: later(5))
        h.pinDirectory(kind: .remote(host: "pve"), path: "/etc/pve", now: t0)
        let ini = SSHServersINI(hosts: ["media", "PVE"], paths: ["media": ["/srv/media/"], "PVE": ["/etc/pve", "/tmp"]])
        let merged = HistoryStore.mergedRemoteDirectories(saved: h.savedRemoteDirectories(now: later(5)), configured: ini)
        #expect(ids(merged) == ["pve:/etc/pve", "media:/srv/media", "PVE:/tmp"])
        #expect(merged[0].pinned)
        #expect(merged[1].count == 2 && merged[1].lastUsed == later(5))
    }

    @Test func mergedRemoteDirectoriesDropDevNullSecretsAndEmptyPaths() {
        let saved = [DirectoryEntry(kind: .remote(host: "m"), path: "  ", count: 1),
                     DirectoryEntry(kind: .remote(host: ""), path: "/srv", count: 1),
                     DirectoryEntry(kind: .local, path: "/Users/me", count: 1)]
        let ini = SSHServersINI(hosts: ["m"], paths: ["m": ["/dev/null", "~/.ssh", "/root/.aws", "/srv/ok"]])
        #expect(ids(HistoryStore.mergedRemoteDirectories(saved: saved, configured: ini)) == ["m:/srv/ok"])
    }

    @Test func mergedRemoteDirectoriesFromSSHINIAloneEnableTheSavedFolderRow() {
        let ini = SSHServersINI.parse("[mediaserver]\n/srv/media\n/root/scripts/\n")
        let merged = HistoryStore.mergedRemoteDirectories(saved: HistoryStore().savedRemoteDirectories(), configured: ini)
        #expect(ids(merged) == ["mediaserver:/srv/media", "mediaserver:/root/scripts"])
        #expect(HistoryStore.mergedRemoteDirectories(saved: [], configured: SSHServersINI.parse(SSHServersINI.template)).isEmpty)
    }

    @Test func mergedRemoteDirectoriesStopAtTheLimit() {
        let ini = SSHServersINI(hosts: ["m"], paths: ["m": (0..<30).map { "/d\($0)" }])
        #expect(HistoryStore.mergedRemoteDirectories(saved: [], configured: ini, limit: 5).count == 5)
        #expect(HistoryStore.mergedRemoteDirectories(saved: [], configured: ini).count == 20)
    }

    // MARK: ⚙ action settings scope

    @Test func actionSettingsScopeFollowsTheAppInFront() {
        #expect(ActionSettingsScope(bundleID: "com.mitchellh.ghostty", url: nil) == .scp)
        #expect(ActionSettingsScope(bundleID: "com.apple.finder", url: nil) == .scp)
        #expect(ActionSettingsScope(bundleID: "com.microsoft.Outlook", url: nil) == .writing)
        #expect(ActionSettingsScope(bundleID: "Cisco-Systems.Spark", url: nil) == .writing)
        #expect(ActionSettingsScope(bundleID: "com.google.Chrome", url: "https://mail.google.com/mail/u/0/") == .writing)
        #expect(ActionSettingsScope(bundleID: "com.google.Chrome", url: "https://github.com/") == .general)
        #expect(ActionSettingsScope(bundleID: "com.apple.TextEdit", url: nil) == .general)
    }

    // MARK: clearing

    @Test func clearRecentKeepsPinned() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "/Users/me/a/x", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/b/x", now: t0, home: home)
        h.pinDirectory(kind: .local, path: "/Users/me/a")
        h.clearRecentDirectoriesAndPaths()
        #expect(h.recentFiles.isEmpty)
        #expect(h.frequentDirectories(now: t0).isEmpty)
        #expect(h.pinnedDirectories.map(\.path) == ["/Users/me/a"])
    }

    @Test func clearPinnedKeepsRecent() {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "/Users/me/a/x", now: t0, home: home)
        h.recordLocalTransfer(filePath: "/Users/me/b/x", now: t0, home: home)
        h.pinDirectory(kind: .local, path: "/Users/me/a")
        h.clearPinnedDirectories()
        #expect(h.pinnedDirectories.isEmpty)
        #expect(h.frequentDirectories(now: t0).map(\.path) == ["/Users/me/b"])
        #expect(h.recentFiles.count == 2)
    }

    @Test func clearRecentHistoryKeepsFolders() {
        var h = HistoryStore()
        h.recordRewrite("shorter")
        h.recordSSH(host: "m", remoteDir: "/srv")
        h.recordRemoteTransfer(host: "m", remotePath: "/srv", isDirectory: true, now: t0)
        h.clearRecentHistory()
        #expect(h.rewriteInstructions.isEmpty && h.sshHosts.isEmpty && h.remoteDirs.isEmpty)
        #expect(h.directories.count == 1)
    }

    // MARK: JSON

    @Test func legacyHistoryJSONDecodesWithNothingLost() throws {
        let legacy = #"{"rewriteInstructions":["make it shorter"],"sshHosts":["mediaserver"],"remoteDirs":{"mediaserver":["/srv/media","~"]}}"#
        let h = try JSONDecoder().decode(HistoryStore.self, from: Data(legacy.utf8))
        #expect(h.rewriteInstructions == ["make it shorter"])
        #expect(h.sshHosts == ["mediaserver"])
        #expect(h.remoteDirs["mediaserver"] == ["/srv/media", "~"])
        #expect(h.directories.isEmpty)
        #expect(h.recentFiles.isEmpty)
    }

    @Test func partialAndEmptyJSONDecode() throws {
        #expect(try JSONDecoder().decode(HistoryStore.self, from: Data("{}".utf8)) == HistoryStore())
        let onlyHosts = try JSONDecoder().decode(HistoryStore.self, from: Data(#"{"sshHosts":["a"]}"#.utf8))
        #expect(onlyHosts.sshHosts == ["a"])
    }

    @Test func roundTripsDirectoriesAndFiles() throws {
        var h = HistoryStore()
        h.recordLocalTransfer(filePath: "/Users/me/a/x.txt", now: t0, home: home)
        h.recordRemoteTransfer(host: "mediaserver", remotePath: "/srv/a.mkv", isDirectory: false, now: t0)
        h.pinDirectory(kind: .remote(host: "mediaserver"), path: "/srv")
        let back = try JSONDecoder().decode(HistoryStore.self, from: JSONEncoder().encode(h))
        #expect(back == h)
    }

    // MARK: ⌃C copy and path helpers

    @Test func copyExpandsLocalPathsToAbsolute() {
        #expect(TransferPaths.copyable("~/Projects/app/build.zip", remote: false, home: home) == "/Users/me/Projects/app/build.zip")
        #expect(TransferPaths.copyable("~", remote: false, home: home) == "/Users/me")
        #expect(TransferPaths.copyable("/Users/me/a/../b//c.txt", remote: false, home: home) == "/Users/me/b/c.txt")
        #expect(TransferPaths.copyable("/tmp/x/", remote: false, home: home).hasSuffix("/x"))
        #expect(!TransferPaths.copyable("~/x", remote: false, home: home).contains("~"))
    }

    @Test func copyKeepsRemotePathsVerbatim() {
        #expect(TransferPaths.copyable("/var/log/nginx/access.log", remote: true, home: home) == "/var/log/nginx/access.log")
        #expect(TransferPaths.copyable("~/builds/app.bin", remote: true, home: home) == "~/builds/app.bin")
    }

    @Test func uncSharesAreLeftAlone() {
        #expect(TransferPaths.absoluteLocal(#"\\server\share\a.txt"#, home: home) == #"\\server\share\a.txt"#)
    }

    @Test func remoteParentAndJoin() {
        #expect(TransferPaths.remoteParent("/srv/a.mkv") == "/srv")
        #expect(TransferPaths.remoteParent("/a") == "/")
        #expect(TransferPaths.remoteParent("~/x") == "~")
        #expect(TransferPaths.remoteParent("x") == "~")
        #expect(TransferPaths.remoteJoin("/srv/", "a.mkv") == "/srv/a.mkv")
        #expect(TransferPaths.remoteJoin("/", "a") == "/a")
        #expect(TransferPaths.remoteJoin("~", "a b.txt") == "~/a b.txt")
        #expect(TransferPaths.remoteJoin("/srv", "/etc/hosts") == "/etc/hosts")
        #expect(TransferPaths.remoteJoin("/srv", "~/x") == "~/x")
    }

    @Test func remoteFolderQuotingKeepsTilde() {
        #expect(TransferPaths.remoteShellQuoted("~") == "\"$HOME\"")
        #expect(TransferPaths.remoteShellQuoted("~/my files/") == "\"$HOME\"/'my files'")
        #expect(TransferPaths.remoteShellQuoted("/srv/it's") == "'/srv/it'\\''s'")
        #expect(TransferPaths.remoteListCommand("/srv") == "ls -1tAp -- '/srv' 2>/dev/null | head -n 60")
    }

    @Test func listingKeepsFilesOnly() {
        let out = "movie.mkv\nsub/\n.\n..\n.env\nid_rsa\nnotes.txt\n\n.hidden\n"
        #expect(TransferPaths.parseListing(out, dir: "/srv") == ["movie.mkv", "notes.txt", ".hidden"])
        #expect(TransferPaths.parseListing("authorized_keys\nconfig\n", dir: "~/.ssh").isEmpty)
    }

    // MARK: palette header and default action

    func downloadItem() -> PaletteItem {
        let a = ActionConfig.load(user: nil).actions.first { $0.id == "path-scp-down" }!
        return PaletteItem(action: a, entity: Entity(.path, "/var/log/nginx/access.log"), score: 12)
    }

    @Test func downloadHeaderNamesTheServer() {
        #expect(PaletteSections.header(for: downloadItem(), sshHost: "mediaserver") == "Download from mediaserver")
        #expect(PaletteSections.header(for: downloadItem(), sshHost: nil) == "Download from server")
        #expect(PaletteSections.header(for: downloadItem(), sshHost: "") == "Download from server")
        #expect(PaletteSections.build([downloadItem()], sshHost: "mediaserver").first?.header == "Download from mediaserver")
    }

    @Test func uploadHeaderIgnoresTheServer() {
        var a = Action(id: "my-upload", title: "Upload {entity} to server…", run: "lens:scp-up")
        a.entity = .path; a.input = .entity
        let item = PaletteItem(action: a, entity: Entity(.path, "/Users/me/a.txt"), score: 12)
        #expect(PaletteSections.header(for: item, sshHost: "mediaserver") == "Upload to server")
    }

    @Test func savedFolderRowOnlyWithSavedFolders() {
        let actions = ActionConfig.load(user: nil).actions
        let saved = actions.first { $0.id == "terminal-scp-down-saved" }
        #expect(saved?.needs == AppContext.savedRemoteDirsCapability)
        #expect(saved?.pick == "lens:remote-dirs")
        #expect(saved?.run == "lens:remote-download")
        var ctx = AppContext()
        ctx.bundleID = "com.mitchellh.ghostty"
        #expect(!ActionMatcher.items(actions, for: ctx).contains { $0.action.id == "terminal-scp-down-saved" })
        ctx.hasSavedRemoteDirs = true
        #expect(ActionMatcher.items(actions, for: ctx).contains { $0.action.id == "terminal-scp-down-saved" })
        ctx.hasSavedRemoteDirs = false
        #expect(ctx.capabilities.isEmpty)
        ctx.bundleID = "com.microsoft.Outlook"
        ctx.hasSavedRemoteDirs = true
        #expect(!ActionMatcher.items(actions, for: ctx).contains { $0.action.id == "terminal-scp-down-saved" })
    }
}
