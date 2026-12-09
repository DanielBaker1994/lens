import Testing
@testable import LensCore

/// Tab completion in the upload / download folder step (ported from the old VM work, 2862bf0).
struct RemoteDirsTests {
    @Test func tabCompletion() {
        let ls = ["lensA/", "lensB/", "lens.txt", "other/"]
        #expect(RemoteDirs.complete(typed: "/tmp/len", listing: ls, dirsOnly: true) == ("/tmp/lens", ["/tmp/lensA/", "/tmp/lensB/"]))
        #expect(RemoteDirs.complete(typed: "/tmp/lensA", listing: ls, dirsOnly: true) == ("/tmp/lensA/", ["/tmp/lensA/"]))
        #expect(RemoteDirs.complete(typed: "/tmp/lens.", listing: ls, dirsOnly: false) == ("/tmp/lens.txt", ["/tmp/lens.txt"]))
        #expect(RemoteDirs.complete(typed: "/tmp/zz", listing: ls, dirsOnly: false) == ("/tmp/zz", []))
        #expect(RemoteDirs.complete(typed: "oth", listing: ls, dirsOnly: true) == ("other/", ["other/"]))
        #expect(RemoteDirs.split("~") == ("~/", ""))
        #expect(RemoteDirs.split("/tmp/len") == ("/tmp/", "len"))
    }

    @Test func remoteListCommandIsQuoted() {
        #expect(RemoteDirs.lsCommand(dir: "") == "ls -1p")
        #expect(RemoteDirs.lsCommand(dir: "~/") == "ls -1p -- ~/")
        #expect(RemoteDirs.lsCommand(dir: "~/my dir/") == "ls -1p -- ~/'my dir/'")
        #expect(RemoteDirs.lsCommand(dir: "/tmp/it's/", hidden: true) == "ls -1pA -- '/tmp/it'\\''s/'")
    }
}
