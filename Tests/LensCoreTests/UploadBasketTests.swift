import Foundation
import Testing
@testable import LensCore

/// Upload › Pick files: marks combine across the screen, whole sets and files inside a set or folder.
@Suite struct UploadBasketTests {
    static func f(_ p: String, missing: Bool = false) -> ScreenFile { ScreenFile(display: (p as NSString).lastPathComponent, path: p, missing: missing) }
    static let a = f("/p/a.png"), b = f("/p/b.png"), gone = f("/p/gone.txt", missing: true)
    static let setFiles = [a, b, gone]
    static let setRow = ScreenFile(display: "shots", path: "", source: "file sets", fileSet: "shots")

    @Test func setRowsHaveTheirOwnIdentity() {
        #expect(Self.setRow.id == "set:shots")
        #expect(Self.a.id == "/p/a.png")
    }

    @Test func spaceOnASetMarksItsPresentFilesThenUnmarksThem() {
        var basket = UploadBasket()
        basket.toggleSet(Self.setFiles)
        #expect(basket.files.map(\.path) == ["/p/a.png", "/p/b.png"], "missing files are left out")
        #expect(basket.isWhole(Self.setFiles) && !basket.isPartial(Self.setFiles))
        basket.toggleSet(Self.setFiles)
        #expect(basket.isEmpty)
    }

    @Test func marksCombineAcrossSourcesAndAFileGoesOnce() {
        var basket = UploadBasket()
        // on screen: notes.txt and a.png (the same file as the set's) marked
        let notes = Self.f("/s/notes.txt")
        var screen = FileMarks([notes, Self.a, Self.setRow])
        screen.toggleCurrent(); screen.toggleCurrent()
        basket.sync(screen)
        #expect(basket.files.map(\.path) == ["/s/notes.txt", "/p/a.png"])
        // the whole set: a.png only once
        basket.toggleSet(Self.setFiles)
        #expect(basket.files.map(\.path) == ["/s/notes.txt", "/p/a.png", "/p/b.png"])
        // inside the set: unmark b.png
        var inside = FileMarks(Self.setFiles)
        basket.restore(into: &inside)
        #expect(inside.marked == ["/p/a.png", "/p/b.png"])
        inside.setCursor(1); inside.toggleCurrent(advance: 0)
        basket.sync(inside)
        #expect(basket.files.map(\.path) == ["/s/notes.txt", "/p/a.png"])
        #expect(basket.isPartial(Self.setFiles))
        // back on the screen: a.png still marked there
        var back = FileMarks([notes, Self.a, Self.setRow])
        basket.restore(into: &back)
        #expect(back.marked == ["/s/notes.txt", "/p/a.png"])
    }

    @Test func missingAndSetRowsNeverGoIn() {
        var basket = UploadBasket()
        basket.add([Self.gone, Self.setRow, Self.a, Self.a])
        #expect(basket.files == [Self.a])
    }

    @Test func wholeSetIsNamedOnlyWhenNothingElseIsMarked() {
        let sets = [(name: "shots", files: Self.setFiles), (name: "other", files: [Self.f("/o/x")])]
        var basket = UploadBasket()
        basket.toggleSet(Self.setFiles)
        #expect(basket.wholeSet(sets) == "shots")
        basket.add([Self.f("/s/extra")])
        #expect(basket.wholeSet(sets) == nil)
        #expect(UploadBasket().wholeSet(sets) == nil)
    }

    @Test func unmarkDropsIds() {
        var m = FileMarks([Self.a, Self.setRow])
        m.toggleAllShown()
        m.unmark([Self.setRow.id])
        #expect(m.marked == [Self.a.id])
    }

    @Test func controlAMarksFileRowsOnlyAndTogglesOffAgain() {
        var m = FileMarks([Self.a, Self.gone, Self.setRow])
        let files: (ScreenFile) -> Bool = { $0.fileSet == nil && !$0.missing }
        m.toggleAllShown(where: files)
        #expect(m.marked == [Self.a.id], "never the set row or the missing file")
        m.toggleAllShown(where: files)
        #expect(m.marked.isEmpty, "all markable rows were marked: ⌃A takes them off")
    }

    @Test func remoteMkdirKeepsHomeAndQuotesTheRest() {
        #expect(TransferPaths.remoteShellQuoted("~/up/my set").hasPrefix("\"$HOME\""))
    }
}
