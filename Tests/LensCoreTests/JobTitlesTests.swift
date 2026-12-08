import Foundation
import Testing
@testable import LensCore

/// UI audit F11: job titles name the payload; clipping cuts the middle of the path, never the host.
@Suite struct JobTitlesTests {
    @Test func titlesNameThePayload() {
        #expect(JobTitles.upload(["/u/proj/a.txt", "/u/proj/b.pdf"], host: "selftest", dest: "/tmp/x")
                == "Upload proj (2 files) → selftest:/tmp/x")
        #expect(JobTitles.upload(["/u/proj/a.txt"], host: "h", dest: "~") == "Upload a.txt → h:~")
        #expect(JobTitles.payload(["/u/proj/a", "/u/proj/sub"], isFolder: { $0.hasSuffix("sub") }) == "proj (2 items)")
        #expect(JobTitles.payload(["/u/a/x", "/u/b/y"]) == "2 files")
        #expect(JobTitles.download(remotePath: "/srv/shots/screenshot.png", host: "media", to: "~/Downloads")
                == "Download screenshot.png from media → ~/Downloads")
    }

    @Test func clipKeepsTheHostWhole() {
        let t = "Upload proj (2 files) → selftest:/tmp/lens-audit-up/deeper/folder"
        let c = JobTitles.clip(t, 48)
        #expect(c.count <= 48)
        #expect(c.hasPrefix("Upload proj (2 files) → selftest:/"))
        #expect(c.contains("…") && c.hasSuffix("folder"))
        let tight = JobTitles.clip("Upload a-very-long-file-name-indeed.tar.gz → mediaserver:/srv/media/incoming", 40)
        #expect(tight.contains("→ mediaserver:"))
        #expect(JobTitles.clip("Short", 40) == "Short")
        #expect(JobTitles.clip("Fix & polish writing · Sonnet in a very long title", 20).count == 20)
    }
}

/// UI audit F15: the pip says what finished with a glyph, not colour alone.
@Suite struct UnseenGlyphTests {
    func rec(_ id: String, _ kind: JobKind, _ state: JobState) -> JobRecord {
        var r = JobRecord(actionID: id, title: id, kind: kind, state: state)
        r.seen = false
        return r
    }

    @Test func glyphPerOutcome() {
        var s = JobStore()
        #expect(s.unseenGlyph == nil)
        s.insert(rec("terminal-scp-up", .transfer, .done))
        #expect(s.unseenGlyph == "↑✓")
        s.insert(rec("path-scp-down", .transfer, .done))
        #expect(s.unseenGlyph == "↓✓")
        s.insert(rec("test-cmd", .command, .done))
        #expect(s.unseenGlyph == "✓")
        s.insert(rec("terminal-scp-up", .transfer, .failed))
        #expect(s.unseenGlyph == "✕")
        s.markAllSeen()
        #expect(s.unseenGlyph == nil)   // Activity opened: the pip clears
    }
}

/// UI audit F17: the File Sets window floats only over drop targets, and its idle status fits 560 pt.
@Suite struct FileSetWindowLevelTests {
    @Test func floatsOnlyOverDropTargets() {
        let lens = "com.danielbaker.lens"
        #expect(FileSetWindowLevel.floats(front: lens, lens: lens))
        for id in ["com.microsoft.Outlook", "com.google.Chrome", "com.apple.finder", "com.apple.Terminal", "Cisco-Systems.Spark"] {
            #expect(FileSetWindowLevel.floats(front: id, lens: lens), "\(id) takes dropped files")
        }
        for id in ["com.apple.dt.Xcode", "com.tinyspeck.slackmacgap", "com.apple.Notes"] {
            #expect(!FileSetWindowLevel.floats(front: id, lens: lens), "\(id): a normal window, never covering it")
        }
        #expect(!FileSetWindowLevel.floats(front: nil, lens: lens))
        #expect(FileSetWindowLevel.idleStatus.count <= 50)
    }
}
