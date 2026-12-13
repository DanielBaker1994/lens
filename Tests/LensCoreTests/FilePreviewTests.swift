import Testing
import Foundation
@testable import LensCore

@Suite struct FilePreviewTests {
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D])
    static let jpg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10])
    static let pdf = Data("%PDF-1.7\n%âãÏÓ".utf8)

    func kind(_ path: String, _ d: Data, dir: Bool = false, exists: Bool = true) -> FilePreview.Kind {
        FilePreview.classify(path: path, isDirectory: dir, exists: exists, headerBytes: d)
    }

    @Test func classifiesEveryKind() {
        #expect(kind("/a/x.png", Self.png) == .image)
        #expect(kind("/a/noext", Self.jpg) == .image)                       // by bytes, never the name
        #expect(kind("/a/x.pdf", Self.pdf) == .pdf)
        #expect(kind("/a/x.bin", Self.pdf) == .pdf)
        #expect(kind("/a/main.swift", Data("import Foundation\nprint(\"héllo\")\n".utf8)) == .text)
        #expect(kind("/a/run", Data("#!/bin/sh\necho hi\n".utf8)) == .text)  // extensionless script
        #expect(kind("/a/logo.svg", Data("<svg xmlns=\"x\"/>".utf8)) == .text)
        #expect(kind("/a/x.zip", Data([0x50, 0x4B, 3, 4, 0, 0, 0, 1])) == .binary)
        #expect(kind("/a/x.bin", Data([0xC3, 0x28, 0x41])) == .binary)      // invalid UTF-8
        #expect(kind("/a/Dir", Data(), dir: true) == .folder)
        #expect(kind("/a/gone.txt", Data(), exists: false) == .missing)
        #expect(kind("/a/gone", Data("text".utf8), dir: true, exists: false) == .missing)   // missing wins
        #expect(kind("/a/empty.txt", Data()) == .text)
        #expect(kind("/a/empty.png", Data()) == .binary)
    }

    @Test func multiByteCharCutByTheWindowStillReadsAsText() {
        var d = Data(repeating: 0x61, count: 4093)
        d.append(contentsOf: "€".utf8)    // 3 bytes, the last one falls outside the 4 KB window
        #expect(d.count == 4096)
        #expect(kind("/a/x.txt", d) == .text)
        d = Data(repeating: 0x61, count: 4095); d.append(contentsOf: "€".utf8)
        #expect(kind("/a/x.txt", d) == .text)
        var nul = Data("text".utf8); nul.append(0)
        #expect(kind("/a/x.txt", nul) == .binary)
    }

    @Test func snippetNeverSplitsACharacter() {
        let s = String(repeating: "é", count: 100)    // 2 bytes each
        let r = FilePreview.textSnippet(from: Data(s.utf8), maxBytes: 11)
        #expect(r.text == String(repeating: "é", count: 5))
        #expect(r.truncated)
        let emoji = Data("ab😀cd".utf8)
        #expect(FilePreview.textSnippet(from: emoji, maxBytes: 4).text == "ab")
        #expect(FilePreview.textSnippet(from: emoji, maxBytes: 100) == (text: "ab😀cd", truncated: false))
    }

    @Test func snippetCapsLinesAndStripsCR() {
        let many = (1...200).map { "line \($0)" }.joined(separator: "\r\n") + "\r\n"
        let r = FilePreview.textSnippet(from: Data(many.utf8))
        #expect(r.truncated)
        #expect(r.text.split(separator: "\n").count == 120)
        #expect(!r.text.contains("\r"))
        let small = FilePreview.textSnippet(from: Data("a\r\nb\r\n".utf8))
        #expect(small == (text: "a\nb", truncated: false))
        #expect(FilePreview.textSnippet(from: Data(), maxBytes: 10) == (text: "", truncated: false))
        #expect(FilePreview.textSnippet(from: Data("1\n2\n3\n".utf8), maxLines: 3).truncated == false)
        #expect(FilePreview.textSnippet(from: Data("1\n2\n3\n4".utf8), maxLines: 3).truncated)
    }

    @Test func metaSummaryLines() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(FilePreview.metaSummary(size: 248_000, dimensions: (1920, 1080), pages: nil, itemCount: nil, modified: nil, now: now) == "1920 × 1080 · 248 KB")
        #expect(FilePreview.metaSummary(size: 1_200_000, dimensions: nil, pages: 4, itemCount: nil, modified: nil, now: now) == "4 pages · 1.2 MB")
        #expect(FilePreview.metaSummary(size: nil, dimensions: nil, pages: 1, itemCount: nil, modified: nil, now: now) == "1 page")
        #expect(FilePreview.metaSummary(size: nil, dimensions: nil, pages: nil, itemCount: 14, modified: nil, now: now) == "14 items")
        #expect(FilePreview.metaSummary(size: 2400, dimensions: nil, pages: nil, itemCount: nil, modified: nil, now: now, encoding: "UTF-8") == "2.4 KB · UTF-8")
        #expect(FilePreview.metaSummary(size: 12, dimensions: nil, pages: nil, itemCount: nil, modified: now.addingTimeInterval(-7200), now: now) == "12 B · 2 h ago")
        #expect(FilePreview.metaSummary(size: nil, dimensions: nil, pages: nil, itemCount: nil, modified: nil, now: now) == "")
    }

    @Test func folderOrderAndKeys() {
        let o = FilePreview.folderOrder([("b.txt", false), (".DS_Store", false), ("Zed", true), ("a.txt", false), ("alpha", true)])
        #expect(o.map(\.name) == ["alpha", "Zed", "a.txt", "b.txt"])
        #expect(FilePreview.folderOrder((0..<100).map { ("f\($0)", false) }).count == 40)
        #expect(FilePreview.cacheKey(path: "/a", modified: Date(timeIntervalSince1970: 1)) != FilePreview.cacheKey(path: "/a", modified: Date(timeIntervalSince1970: 2)))
    }

    @Test func commandShiftPTogglesThePane() {
        let p = KeyStroke(keyCode: 35, characters: "p", cmd: true, shift: true)
        #expect(RecentKey.classify(p, queryEmpty: true) == .togglePreview)
        #expect(RecentKey.classify(p, queryEmpty: false, shots: true) == .togglePreview)    // with a filter typed, and on Recent Screenshots
        #expect(RecentKey.classify(KeyStroke(keyCode: 35, characters: "p", cmd: true), queryEmpty: true) == nil)
        #expect(RecentKey.classify(KeyStroke(keyCode: 35, characters: "p", ctrl: true), queryEmpty: true) == nil)
        for s in [KeyScope.recent, .screenshots] {
            #expect(LensKeys.rows(for: s).contains { $0.keys == "⌘⇧P" }, "key sheet lists ⌘⇧P on \(s)")
        }
    }
}
