import Foundation
import Testing
@testable import LensCore

/// SCP local → remote / SCP remote → local (design A: one scp line).
@Suite struct SCPLineTests {
    let servers = [SCPChoice("utm-ubuntu"), SCPChoice("prod-web1"), SCPChoice("utm"), SCPChoice("build-utm2")]

    // MARK: Tab order per direction

    @Test func partsFollowScpOrder() {
        #expect(SCPDirection.download.parts == [.server, .remotePath, .saveTo])
        #expect(SCPDirection.upload.parts == [.send, .server, .remotePath])
        #expect(SCPDirection.download.part(after: .server) == .remotePath)
        #expect(SCPDirection.download.part(after: .remotePath) == .saveTo)
        #expect(SCPDirection.download.part(after: .saveTo) == nil)          // Tab at the right end stays
        #expect(SCPDirection.download.part(before: .server) == nil)
        #expect(SCPDirection.upload.part(after: .send) == .server)
        #expect(SCPDirection.upload.part(before: .server) == .send)
        #expect(SCPDirection.upload.part(after: .remotePath) == nil)
    }

    @Test func swapKeepsThePartWhenItExists() {
        #expect(SCPDirection.download.swapped == .upload)
        #expect(SCPDirection.upload.landing(from: .remotePath) == .remotePath)
        #expect(SCPDirection.upload.landing(from: .saveTo) == .server)
        #expect(SCPDirection.download.landing(from: .send) == .server)
        #expect(SCPDirection.download.title == "SCP remote → local")
        #expect(SCPDirection.upload.menuTitle == "SCP Local → Remote…")
    }

    // MARK: filter order and ghost text

    @Test func filterPutsStartsFirstThenContainsWithoutReordering() {
        let shown = SCPMatch.filter(servers, typed: "ut").map(\.value)
        #expect(shown == ["utm-ubuntu", "utm", "build-utm2"])
        #expect(SCPMatch.filter(servers, typed: "").map(\.value) == servers.map(\.value))
        #expect(SCPMatch.filter(servers, typed: "UTM").map(\.value) == ["utm-ubuntu", "utm", "build-utm2"])
        #expect(SCPMatch.filter(servers, typed: "zz").isEmpty)
    }

    @Test func pathNameStartCountsAsStart() {
        let paths = [SCPChoice("/srv/old/report-media.txt"), SCPChoice("/srv/media"), SCPChoice("/mnt/x")]
        #expect(SCPMatch.filter(paths, typed: "med").map(\.value) == ["/srv/media", "/srv/old/report-media.txt"])
        #expect(SCPMatch.filter(paths, typed: "/srv").map(\.value) == ["/srv/old/report-media.txt", "/srv/media"])
    }

    @Test func ghostIsTheRestOfTheFirstStartingMatch() {
        #expect(SCPMatch.ghost(servers, typed: "ut") == "m-ubuntu")
        #expect(SCPMatch.ghost(servers, typed: "UT") == "m-ubuntu")
        #expect(SCPMatch.ghostValue(servers, typed: "UT") == "utm-ubuntu")   // taking it writes the choice's spelling
        #expect(SCPMatch.ghost(servers, typed: "") == nil)
        #expect(SCPMatch.ghost(servers, typed: "build-utm2") == nil)          // already complete
        #expect(SCPMatch.ghost(servers, typed: "ubuntu") == nil)              // contains only: no inline ghost
        #expect(SCPMatch.ghost(servers, typed: "utm") == nil)                 // an exact name wins over longer ones
        #expect(SCPMatch.ghost(servers, typed: "utm-") == "ubuntu")
    }

    // MARK: ⌃Y: ghost, list, step

    @Test func controlYTakesTheGhostAndStaysClosed() {
        var c = SCPCompletion()
        #expect(c.controlY(text: "pro", choices: servers) == "prod-web1")
        #expect(!c.listOpen)
        c.typed("prod-web1")                 // the echo of Lens's own fill is not typing
        #expect(c.filled == "prod-web1")
    }

    @Test func downArrowOpensTheClosedListAndHighlightsTheFirstRow() {
        var c = SCPCompletion()
        #expect(!c.listOpen)
        #expect(c.step(1, text: "", choices: servers) == "utm-ubuntu", "↓ on a closed list opens it and fills the first row, like ⌃Y")
        #expect(c.listOpen && c.highlighted == 0)
        var up = SCPCompletion()
        #expect(up.step(-1, text: "", choices: servers) == "build-utm2", "↑ on a closed list opens it at the last row")
    }

    @Test func transferFailureToastNamesTheDirectionAndTheFirstReason() {
        let msg = "scp upload failed.\nPermission denied (publickey).\nscp: /srv/x: Permission denied\n\nLog: ~/Library/Logs/lens/lens.log"
        let up = TransferFailure.toast(upload: true, message: msg)
        #expect(up.title == "Upload failed" && up.detail == "Permission denied (publickey).")
        let down = TransferFailure.toast(upload: false, message: "scp download failed.\nscp: /nope: No such file or directory")
        #expect(down.title == "Download failed" && down.detail == "scp: /nope: No such file or directory")
        let generic = TransferFailure.toast(upload: false, message: "scp download failed.\nTransfer failed.\nscp: /x: No such file or directory")
        #expect(generic.detail == "scp: /x: No such file or directory", "the generic hint is skipped for scp's own line")
        #expect(TransferFailure.toast(upload: false, message: nil).detail == "See Activity (⌘Y)")
        #expect(TransferFailure.toast(upload: true, message: "Couldn't make the folder /x on utm.\nmkdir: denied").detail == "Couldn't make the folder /x on utm.")
    }

    @Test func pickedFilesJoinSendWithoutDuplicates() {
        #expect(UploadBasket.merged(["/a", "/b"], with: ["/b", "/c", "/c"]) == ["/a", "/b", "/c"])
        #expect(UploadBasket.merged([], with: ["/x"]) == ["/x"])
        #expect(SCPLineCheck.check(direction: .upload, server: "utm", remotePath: "/tmp/", saveTo: "", send: [], home: "/Users/x") == .fix(.send, "Nothing to send: ⌃O picks files"))
    }

    @Test func controlYOnEmptyOpensThenStepsAndFills() {
        var c = SCPCompletion()
        #expect(c.controlY(text: "", choices: servers) == nil)
        #expect(c.listOpen && c.highlighted == nil)
        #expect(c.controlY(text: "", choices: servers) == "utm-ubuntu")
        #expect(c.highlighted == 0)
        c.typed("utm-ubuntu")                // echo
        #expect(c.controlY(text: "utm-ubuntu", choices: servers) == "prod-web1")   // the list keeps its filter
        #expect(c.shown(servers).count == 4)
        #expect(c.controlY(text: "prod-web1", choices: servers) == "utm")
        #expect(c.controlY(text: "utm", choices: servers) == "build-utm2")
        #expect(c.controlY(text: "build-utm2", choices: servers) == "utm-ubuntu")  // wraps
    }

    @Test func controlYWithoutGhostOpensTheFilteredList() {
        var c = SCPCompletion()
        #expect(c.controlY(text: "ubuntu", choices: servers) == nil)
        #expect(c.listOpen)
        #expect(c.shown(servers).map(\.value) == ["utm-ubuntu"])
    }

    @Test func arrowsStepBothWaysAndOpenTheList() {
        var c = SCPCompletion()
        #expect(c.step(-1, text: "", choices: servers) == "build-utm2")
        #expect(c.listOpen)
        #expect(c.step(-1, text: "build-utm2", choices: servers) == "utm")
        #expect(c.step(1, text: "utm", choices: servers) == "build-utm2")
    }

    @Test func typingRefiltersAndDropsTheHighlight() {
        var c = SCPCompletion()
        _ = c.controlY(text: "", choices: servers)
        _ = c.controlY(text: "", choices: servers)
        c.typed("utm-ubuntux")
        #expect(c.highlighted == nil && c.listOpen && c.filter == "utm-ubuntux")
        #expect(c.shown(servers).isEmpty)
    }

    @Test func escapePutsTheTypedTextBack() {
        var c = SCPCompletion()
        _ = c.controlY(text: "u", choices: servers)          // ghost taken? "u" → utm-ubuntu
        var d = SCPCompletion()
        _ = d.controlY(text: "", choices: servers)
        _ = d.controlY(text: "", choices: servers)
        #expect(d.close() == "")                            // a row had filled the part: back to what was typed
        #expect(!d.listOpen && d.highlighted == nil)
        var e = SCPCompletion()
        _ = e.controlY(text: "", choices: servers)
        #expect(e.close() == nil)                           // nothing filled: the text stays
        #expect(c.close() == nil)                           // no list open
    }

    @Test func tabLeavesWithTheRowTaken() {
        var c = SCPCompletion()
        _ = c.controlY(text: "", choices: servers)
        let v = c.controlY(text: "", choices: servers)
        c.leave()
        #expect(v == "utm-ubuntu" && !c.listOpen && c.highlighted == nil)
    }

    @Test func backspaceForgetsOnlyHistoryRows() {
        var rows = [SCPChoice("/srv/a.png", forgettable: true), SCPChoice("/srv/b", forgettable: true), SCPChoice("/srv/ini")]
        var c = SCPCompletion()
        _ = c.controlY(text: "", choices: rows)
        _ = c.controlY(text: "", choices: rows)
        let gone = c.forgetHighlighted(rows)
        #expect(gone?.value == "/srv/a.png")
        rows.removeFirst()
        #expect(c.afterForget(rows) == "/srv/b")            // the highlight moves to the row now in that place
        _ = c.controlY(text: "", choices: rows)             // → /srv/ini
        #expect(c.forgetHighlighted(rows) == nil)           // ssh.ini folders are not forgotten
    }

    // MARK: history: direction, time, order, merge

    @Test func historyIsMostRecentFirstWithDirectionAndCount() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var s = HistoryStore()
        s.recordTransfer(host: "utm", path: "/srv/a.png", direction: .download, now: t0)
        s.recordTransfer(host: "utm", path: "/srv/drop/", direction: .upload, now: t0.addingTimeInterval(-8 * 86_400))
        s.recordTransfer(host: "utm", path: "/srv/both", direction: .upload, now: t0.addingTimeInterval(-3600 * 30))
        s.recordTransfer(host: "utm", path: "/srv/both", direction: .download, now: t0.addingTimeInterval(-3600 * 26))
        s.recordTransfer(host: "other", path: "/x", direction: .download, now: t0)
        let now = t0.addingTimeInterval(2 * 3600)
        let rows = s.remotePathChoices(host: "UTM", configured: ["/srv/media/", "/srv/drop"], now: now)
        #expect(rows.map(\.value) == ["/srv/a.png", "/srv/both", "/srv/drop", "/srv/media"])
        #expect(rows[0].meta == "↓ downloaded · 2 h ago")
        #expect(rows[1].meta == "↑↓ both · yesterday · 2×")
        #expect(rows[2].meta == "↑ uploaded · last week")
        #expect(rows[3].meta == "ssh.ini" && !rows[3].forgettable)
        #expect(rows[0].forgettable)
    }

    @Test func olderHistoryWithoutDirectionComesAfterAndOldFilesStillDecode() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var old = HistoryStore()
        old.recordRemoteTransfer(host: "utm", remotePath: "/srv/old.txt", isDirectory: false, now: t0.addingTimeInterval(-86_400 * 3))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        json.removeValue(forKey: "remoteTransfers")          // a history.json written before SCP lines
        var s = try JSONDecoder().decode(HistoryStore.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(s.remoteTransfers.isEmpty)
        s.recordTransfer(host: "utm", path: "/srv/new", direction: .upload, now: t0)
        let rows = s.remotePathChoices(host: "utm", configured: [], now: t0)
        #expect(rows.map(\.value) == ["/srv/new", "/srv/old.txt", "/srv"])
        #expect(rows[1].meta == "used · 3 days ago")
        let back = try JSONDecoder().decode(HistoryStore.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }

    @Test func forgetRemovesThePathEverywhere() {
        var s = HistoryStore()
        s.recordRemoteTransfer(host: "utm", remotePath: "/srv/a.png", isDirectory: false)
        s.recordTransfer(host: "utm", path: "/srv/a.png", direction: .download)
        s.forgetTransfer(host: "utm", path: "/srv/a.png")
        #expect(!s.remotePathChoices(host: "utm", configured: []).map(\.value).contains("/srv/a.png"))
    }

    @Test func secretsAndEmptyHostsAreNotRecorded() {
        var s = HistoryStore()
        s.recordTransfer(host: "utm", path: "~/.ssh/id_ed25519", direction: .download)
        s.recordTransfer(host: " ", path: "/srv/x", direction: .download)
        #expect(s.remoteTransfers.isEmpty)
    }

    @Test func relativeAges() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(RelativeAge.text(now.addingTimeInterval(-20), now: now) == "just now")
        #expect(RelativeAge.text(now.addingTimeInterval(-600), now: now) == "10 min ago")
        #expect(RelativeAge.text(now.addingTimeInterval(-7200), now: now) == "2 h ago")
        #expect(RelativeAge.text(now.addingTimeInterval(-86_400 * 1.5), now: now) == "yesterday")
        #expect(RelativeAge.text(now.addingTimeInterval(-86_400 * 4), now: now) == "4 days ago")
        #expect(RelativeAge.text(now.addingTimeInterval(-86_400 * 9), now: now) == "last week")
        #expect(RelativeAge.text(now.addingTimeInterval(-86_400 * 30), now: now) == "4 weeks ago")
    }

    // MARK: server rows

    @Test func serverRowsSaySourcesAndPassword() {
        let rows = SCPServers.choices(active: "utm", configured: ["utm", "media"], recent: ["media", "old"],
                                      sshConfig: ["utm", "pve"], isPAM: { $0 == "pve" })
        #expect(rows.map(\.value) == ["utm", "media", "old", "pve"])
        #expect(rows[0].meta == "this pane · ssh.ini · ~/.ssh/config")
        #expect(rows[1].meta == "ssh.ini · recent")
        #expect(rows[3].meta == "~/.ssh/config" && rows[3].badge == "password")
        #expect(rows[0].badge == nil)
    }

    // MARK: Save to (local folders)

    @Test func localFolderCompletion() {
        let home = "/Users/me"
        #expect(LocalFolders.split("~/Doc") == ("~/", "Doc"))
        #expect(LocalFolders.split("x") == ("", "x"))
        let rows = LocalFolders.choices(typed: "~/Do", listing: ["Downloads", "Documents", ".dot", "Desktop"],
                                        recent: ["/Users/me/proj/out", "/tmp"], home: home)
        #expect(rows.map(\.value).prefix(3) == ["~/Desktop/", "~/Documents/", "~/Downloads/"])
        #expect(!rows.map(\.value).contains("~/.dot/"))
        #expect(rows.map(\.value).contains("~/proj/out/") && rows.map(\.value).contains("/tmp/"))
        #expect(SCPMatch.ghost(rows, typed: "~/Do") == "cuments/")
        #expect(LocalFolders.absolute("", home: home) == "/Users/me/Downloads")
        #expect(LocalFolders.absolute("~/x/", home: home) == "/Users/me/x")
    }

    // MARK: the scp command

    @Test func scpCommandWords() {
        #expect(SCPCommand.argv(direction: .download, host: "utm", remotePath: "/srv/a b/", local: ["/Users/me/Downloads"])
                == ["scp", "-r", "utm:/srv/a b", "/Users/me/Downloads"])
        #expect(SCPCommand.argv(direction: .upload, host: "utm", remotePath: "~/drop", local: ["/a.png", "/b c.txt"])
                == ["scp", "-r", "/a.png", "/b c.txt", "utm:~/drop"])
        #expect(SCPCommand.remoteSpec(host: "utm", path: "/srv/a b") == "'utm:/srv/a b'")
        #expect(SCPCommand.remoteSpec(host: "utm", path: "~") == "'utm':~")
        #expect(SCPCommand.remoteSpec(host: "utm", path: "~/x y") == "'utm':~'/x y'")
        #expect(SCPCommand.shell(options: "-r -o BatchMode=no", sources: ["'/a b'"], dest: "'utm:/srv'")
                == "scp -r -o BatchMode=no -- '/a b' 'utm:/srv'")
        #expect(SCPCommand.preview(direction: .download, host: "utm", remotePath: "/srv/a.png", local: ["/Users/me/Downloads/"], home: "/Users/me")
                == "scp -r utm:/srv/a.png ~/Downloads/")
        #expect(SCPCommand.preview(direction: .upload, host: "", remotePath: "", local: ["/Users/me/a b.png"], home: "/Users/me")
                == "scp -r '~/a b.png' SERVER:~")
    }

    @Test func checkSaysWhatToFix() {
        let home = "/Users/me"
        #expect(SCPLineCheck.check(direction: .download, server: "", remotePath: "/x", saveTo: "", send: [], home: home)
                == .fix(.server, "Type a server (⌃Y lists them)"))
        if case .fix(.remotePath, _) = SCPLineCheck.check(direction: .download, server: "utm", remotePath: " ", saveTo: "", send: [], home: home) {} else {
            Issue.record("an empty Remote path must be asked for on download")
        }
        #expect(SCPLineCheck.check(direction: .download, server: "utm", remotePath: "/srv/a/", saveTo: "", send: [], home: home)
                == .download(host: "utm", remotePath: "/srv/a", saveTo: "/Users/me/Downloads"))
        #expect(SCPLineCheck.check(direction: .upload, server: "utm", remotePath: "", saveTo: "", send: ["/a"], home: home)
                == .upload(host: "utm", sources: ["/a"], remotePath: "~"))
        if case .fix(.send, _) = SCPLineCheck.check(direction: .upload, server: "utm", remotePath: "", saveTo: "", send: [], home: home) {} else {
            Issue.record("an upload with nothing marked must go to Send")
        }
        if case .fix(.server, _) = SCPLineCheck.check(direction: .upload, server: "-oProxy", remotePath: "", saveTo: "", send: ["/a"], home: home) {} else {
            Issue.record("a leading - is not a server")
        }
    }
}
