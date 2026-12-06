import Testing
@testable import LensCore

@Suite struct DictionaryFileTests {
    @Test func parseKeepsCommentsIgnoresBlanks() {
        let f = DictionaryFile.parse("# head\n\n  Proxmox  \n\r\n# note\nWebex\n")
        #expect(f.comments == ["# head", "# note"])
        #expect(f.words == ["Proxmox", "Webex"])
    }

    @Test func dedupesCaseInsensitivelyKeepingFirstCasing() {
        let f = DictionaryFile.parse("Proxmox\nproxmox\nPROXMOX\nTailscale\n")
        #expect(f.words == ["Proxmox", "Tailscale"])
    }

    @Test func addIsCaseInsensitiveAndTrims() {
        var f = DictionaryFile()
        let a = f.add("  Webex "), b = f.add("webex"), c = f.add("   "), d = f.add("# comment")
        #expect(a)
        #expect(!b && !c && !d)
        #expect(f.words == ["Webex"])
        #expect(f.contains("WEBEX"))
    }

    @Test func removeIsCaseInsensitive() {
        var f = DictionaryFile.parse("Proxmox\nWebex\n")
        let first = f.remove("proxmox"), second = f.remove("proxmox")
        #expect(first)
        #expect(!second)
        #expect(f.words == ["Webex"])
    }

    @Test func serializeSortsKeepsHeaderEndsWithNewline() {
        var f = DictionaryFile.parse("# mine\nWebex\nproxmox\n")
        f.add("Tailscale")
        #expect(f.serialized() == "# mine\nproxmox\nTailscale\nWebex\n")
    }

    @Test func emptyFileGetsDefaultHeader() {
        #expect(DictionaryFile().serialized() == DictionaryFile.defaultHeader + "\n")
    }

    @Test func roundTripIsStable() {
        let text = "# a\nAlpha\nBeta\n"
        #expect(DictionaryFile.parse(text).serialized() == text)
        let once = DictionaryFile.parse("zed\nAlpha\n").serialized()
        #expect(DictionaryFile.parse(once).serialized() == once)
    }

    @Test func keysAreLowercased() {
        #expect(DictionaryFile.parse("Proxmox\n").keys == ["proxmox"])
    }
}
