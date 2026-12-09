import Foundation
import Testing
@testable import LensCore

/// The writing tools never "correct" names, mentions, emails, links, code, Markdown or technical identifiers.
struct ProtectedTextTests {
    func protects(_ text: String, _ word: String) -> Bool {
        let r = (text as NSString).range(of: word)
        return ProtectedText.isProtected(r, in: ProtectedText.ranges(in: text))
    }

    @Test(arguments: [
        ("Thanks Siobhan for the notes.", "Siobhan"),                  // a name inside a sentence
        ("Looping in @Aoife Ni Bhriain for review.", "Bhriain"),       // an Outlook @mention, first and last name
        ("cc @dbaker please", "dbaker"),
        ("Mail siobhan.oconnor@contoso.com today.", "oconnor"),        // an email address
        ("See https://wiki.corp/x/AbcDef here.", "AbcDef"),
        ("Run `kubeclt get pods` first.", "kubeclt"),                  // inline code
        ("The ~~deprected~~ flag is gone.", "deprected"),              // Markdown strike
        ("This is **importnat** now.", "importnat"),                   // Markdown bold
        ("Restart PaymentService tonight.", "PaymentService"),         // a service / class name
        ("the useStaet hook", "useStaet"),                             // camelCase
        ("deploy order-servce to prod", "order-servce"),               // kebab-case
        ("set max_retrys to 3", "max_retrys"),                         // snake_case
        ("edit config.yamll now", "config.yamll"),                     // dotted / file name
        ("the KUBERNTES cluster", "KUBERNTES"),                        // ALL CAPS
        ("pass --dry-runn to it", "--dry-runn"),                       // a flag
        ("see [the docz](https://x.y/z) page", "docz"),                // a Markdown link's text
        ("| Servce | Owner |", "Servce"),                               // a Markdown table row
    ])
    func protectedTokens(_ text: String, _ word: String) {
        #expect(protects(text, word), "\(word) in “\(text)” should be left alone")
    }

    @Test func ordinaryWordsAndSentenceStartsAreNotProtected() {
        #expect(!protects("We will recieve it monday.", "recieve"))
        #expect(!protects("Their going home.", "Their"))               // a sentence start can still be a grammar fix
        #expect(!protects("Hi team. Teh build failed.", "Teh"))
    }

    @Test func restorePutsBackProtectedChangesAndKeepsTheRest() {
        let original = "Thanks Siobhan, we will recieve the PaymentService logs from @Aoife Ni Bhriain."
        let model = "Thanks Siobhán, we will receive the Payment Service logs from @Aoife Ní Bhriain."
        #expect(ProtectedText.restore(original: original, revised: model)
                == "Thanks Siobhan, we will receive the PaymentService logs from @Aoife Ni Bhriain.")
    }

    @Test func restoreKeepsMarkdownAndEmailsExactly() {
        let original = "The ~~old~~ path is `src/mian.swift`, ask jo.smith@corp.com. It dont work."
        let model = "The ~old~ path is `src/main.swift`, ask jo.smith@corp.com. It doesn't work."
        #expect(ProtectedText.restore(original: original, revised: model)
                == "The ~~old~~ path is `src/mian.swift`, ask jo.smith@corp.com. It doesn't work.")
    }

    @Test func shapeNotAListDecidesWhatIsCorrectable() {
        // nothing below is listed anywhere: none of it is a plain word, so it stays as written
        for w in ["Ns3Bucket", "x86_64", "v2", "k8s", "pre-prod", "foo/bar", "a+b", "#general", "$HOME", "~/x", "IDs", "iOS", "2fa"] {
            #expect(protects("check \(w) today", w), "\(w) should be left alone")
        }
        for w in ["recieve", "dont", "don't", "teh"] { #expect(!protects("we \(w) it", w), "\(w) is a plain word") }
    }

    @Test func aNameAtASentenceStartIsKnownFromTheThread() {
        let mine = "Siobhan, can you check?"
        let r = (mine as NSString).range(of: "Siobhan")
        #expect(!ProtectedText.isProtected(r, in: ProtectedText.ranges(in: mine)))
        #expect(ProtectedText.isProtected(r, in: ProtectedText.ranges(in: mine, context: "From: Siobhan Murphy\nSent: Monday")))
        #expect(ProtectedText.isProtected(r, in: ProtectedText.ranges(in: mine + " Thanks to Siobhan too.")))   // seen mid-sentence
    }

    @Test func punctuationFixesInsideProtectedTextAreKept() {
        #expect(ProtectedText.restore(original: "See **Note* and `cmd' now.", revised: "See **Note** and `cmd` now.")
                == "See **Note** and `cmd` now.")
        #expect(ProtectedText.restore(original: "Ask PaymentServce.", revised: "Ask PaymentService.") == "Ask PaymentServce.")
    }

    @Test func grammarStillReachesWordsBesideNamesAndIdentifiers() {
        // grammar rules skip only never-prose text, so these still get fixed
        let g = ProtectedText.grammarRanges(in: "All of our APIs was down and me and Sam left.")
        let ns = "All of our APIs was down and me and Sam left." as NSString
        #expect(!ProtectedText.isProtected(ns.range(of: "APIs was"), in: g))
        #expect(!ProtectedText.isProtected(ns.range(of: "Sam"), in: g))
        #expect(ProtectedText.isProtected(("cc @Aoife Ni please" as NSString).range(of: "Ni"),
                                         in: ProtectedText.grammarRanges(in: "cc @Aoife Ni please")))
    }
}
