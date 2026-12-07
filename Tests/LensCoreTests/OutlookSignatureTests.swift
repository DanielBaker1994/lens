import Foundation
import Testing
@testable import LensCore

/// Same invariants as EmailSplitHardeningTests: `mine` is the exact UTF-16 prefix, nothing lost or invented.
private func expectInvariants(_ body: String, _ s: EmailSplit.Parts, sourceLocation: SourceLocation = #_sourceLocation) {
    let ns = body as NSString
    #expect(s.mineLength == (s.mine as NSString).length, sourceLocation: sourceLocation)
    #expect(Array(ns.substring(to: min(s.mineLength, ns.length)).utf16) == Array(s.mine.utf16), sourceLocation: sourceLocation)
    #expect(Array(body.utf16).suffix(s.rest.utf16.count) == ArraySlice(s.rest.utf16), sourceLocation: sourceLocation)
    let squash = { (t: String) in String(t.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }) }
    #expect(squash(s.mine + s.signature + s.rest) == squash(body), sourceLocation: sourceLocation)
}

private let thread = "________________________________\nFrom: Sam Lee <sam@x.com>\nSent: Friday, December 5, 2026 9:00 AM\nTo: Dan\nSubject: Re: plan\n\nOld text"

@Suite("EmailSplit · Outlook signatures")
struct OutlookSignatureTests {
    @Test(arguments: [
        "Best,\nDaniel Baker\nSenior Engineer\nAcme Corp\nM: 555-123-4567",
        "Daniel Baker\nSenior Engineer\nAcme Corp\nM: 555-123-4567\ndaniel@company.com",
        "\n\nBest,\nDaniel Baker\nSenior Engineer\nAcme Corp",
        "\u{FFFC}\nDaniel Baker\nSenior Engineer\n\nM: 555-123-4567\ndaniel@acme.com",
        "-- \nDaniel Baker",
    ])
    func emptyDraftWithOnlyTheAutoInsertedSignature(_ body: String) {
        for b in [body, body + "\n\n" + thread] {
            let s = EmailSplit.split(b)
            #expect(s.mine.isEmpty && s.mineLength == 0, "mine: \(s.mine.debugDescription)")
            #expect(s.signature.contains("Daniel Baker"))
            expectInvariants(b, s)
        }
    }

    @Test func htmlSignatureWithLogosBlankLinesAddressAndLabels() {
        let prose = "Hi Priya,\n\nThe rollout plan is attached; let's review it on Friday.\u{00A0}"
        let sig = "\u{FFFC}\nDaniel Baker\u{200B}\nSenior Engineer | Platform\n\u{FEFF}Acme Corp\n\n123 King St W, Suite 400\nToronto, ON M5V 2T6\nM: +1 416 555 0100\nE: daniel.baker@acme.com\nW: www.acme.com\n\u{FFFC} \u{FFFC}"
        let body = prose + "\n\n" + sig
        let s = EmailSplit.split(body)
        #expect(s.mine == "Hi Priya,\n\nThe rollout plan is attached; let's review it on Friday.")   // trailing NBSP trimmed
        #expect(s.signature == sig)
        expectInvariants(body, s)
    }

    @Test func nineLineCorporateSignatureAboveQuotedReply() {
        let prose = "Hi Sam,\n\nApproved. We need to finalize the rollout plan before Friday."
        let sig = "Daniel Baker\nSenior Engineer\nPlatform Infrastructure\nAcme Corporation\n100 Main Street, Floor 12\nNew York, NY 10001\nTel: +1 212 555 0100\ndaniel.baker@acme.com\nwww.acme.com"
        let body = prose + "\n\n" + sig + "\n\n" + thread
        let s = EmailSplit.split(body)
        #expect(s.mine == prose)
        #expect(s.signature == sig)
        #expect(s.rest.hasPrefix("____"))
        expectInvariants(body, s)
    }

    @Test func groupedSignatureWithOneBlankLine() {
        let body = "Thanks for the review.\n\nDaniel Baker\nSenior Engineer\nAcme Corp\n\nM: 555-123-4567\ndaniel@acme.com\nwww.acme.com"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Thanks for the review.")
        #expect(s.signature.hasPrefix("Daniel Baker"))
        expectInvariants(body, s)
    }

    @Test(arguments: ["Thanks in advance,", "Thank you in advance,", "Appreciate it,", "With gratitude,", "Kindest,",
                      "Warmly,", "Respectfully yours,", "Sincerely yours,", "Best regards,", "See you soon,"])
    func moreClosings(_ closing: String) {
        let body = "Can you send the deck?\n\n\(closing)\nDaniel"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Can you send the deck?")
        #expect(s.signature == "\(closing)\nDaniel")
        expectInvariants(body, s)
    }

    @Test(arguments: ["---", "___", "———"])
    func ruleAboveSignature(_ rule: String) {
        let body = "Quick update below.\n\n\(rule)\nDaniel Baker\nAcme Corp"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Quick update below.")
        #expect(s.signature.hasPrefix(rule))
        expectInvariants(body, s)
    }

    @Test(arguments: [
        "We need to finalize the rollout plan before Friday.",
        "Let's meet at 2:30 PM to walk through the details.",
        "Hi Sam,\n\nPlease call me at 555-123-4567 tomorrow if anything comes up.\n\nThe draft is at https://acme.com/plan so please review it.",
        "Hi Sam,\n\nPlease cc bob@corp.com on the invite for tomorrow.",
        "Hi team,\n\nAgenda\n---\nWe review the budget first.\nThen the hiring plan.",
        "Hi team,\n\nNotes\n\nCall me on 555-123-4567\nor email dan@acme.com",
        "Best,\nDan",
        "Thanks,\nDan\nStaff Engineer",
    ])
    func proseIsNeverEaten(_ body: String) {
        let s = EmailSplit.split(body)
        #expect(s.signature.isEmpty, "split off: \(s.signature.debugDescription)")
        #expect(s.mine == body)
        expectInvariants(body, s)
    }

    @Test func oneLineAboveAGapIsNotPulledIntoTheSignature() {
        let body = "Hi Sam,\n\nThanks Sam\n\nDaniel Baker\nM: 555-123-4567"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Hi Sam,\n\nThanks Sam")
        #expect(s.signature == "Daniel Baker\nM: 555-123-4567")
        expectInvariants(body, s)
    }

    @Test func contactAndAddressLines() {
        for line in ["M: 555-123-4567", "Tel: +44 20 7946 0958", "E: dan@acme.com", "LinkedIn: linkedin.com/in/dbaker", "Fax: 020 7946 0959"] {
            #expect(EmailSplit.isContactLine(line), "\(line)")
        }
        for line in ["Please cc bob@corp.com on the invite for tomorrow.", "Call me at +1 555 123 4567 when you are free."] {
            #expect(!EmailSplit.isContactLine(line), "\(line)")
        }
        for line in ["123 King St W, Suite 400", "Toronto, ON M5V 2T6", "New York, NY 10001", "London EC2N 4AY"] {
            #expect(EmailSplit.isAddressLine(line), "\(line)")
        }
        #expect(!EmailSplit.isAddressLine("We need to finalize the rollout plan before Friday."))
        #expect(!EmailSplit.isSignatureLine("Let's meet at 2:30 PM to walk through the details."))
        #expect(EmailSplit.isSignatureLine("\u{FFFC} Acme Corp\u{200B}"))
    }
}

@Suite("EmailSplit · pipe / bullet signature bars")
struct PipeSignatureTests {
    static let bars = [
        "collin powell  |  company  |  M5V 2T6  |  collin@company.com",
        "Collin Powell  |  Acme Corp  |  M5V 2T6  |  collin@acme.com",
        "collin powell | Acme Corp | 10001 | collin@acme.com",
        "Collin Powell\u{00A0}|\u{00A0}Acme Corp\u{00A0}|\u{00A0}London EC2N 4AY\u{00A0}|\u{00A0}collin@acme.com\u{200B}",
    ]

    @Test(arguments: bars)
    func barAfterABodyIsStrippedAndTheBodyIsClean(_ bar: String) {
        let prose = "Hi Sam,\n\nThe rollout plan is attached. Let me know what you think."
        for body in [prose + "\n\n" + bar, prose + "\n\n" + bar + "\n\n" + thread] {
            let s = EmailSplit.split(body)
            #expect(s.mine == prose, "mine: \(s.mine.debugDescription)")
            #expect(EmailSplit.cleanLine(s.signature).hasPrefix(EmailSplit.cleanLine(bar)))
            #expect(WritingRules.checkLocalRules(in: s.mine).isEmpty)
            expectInvariants(body, s)
        }
    }

    @Test(arguments: bars)
    func draftHoldingOnlyTheBarIsEmpty(_ bar: String) {
        for body in [bar, "\n" + bar + "\n", bar + "\n\n" + thread] {
            let s = EmailSplit.split(body)
            #expect(s.mine == "" && s.mineLength == 0, "mine: \(s.mine.debugDescription)")
            expectInvariants(body, s)
        }
    }

    @Test(arguments: [
        "Collin Powell  |  Senior Director, Platform Engineering  |  Acme Corporation  |  123 King St W, Toronto  |  collin.powell@acme.com",
        "Collin Powell  •  Senior Director  •  Acme Corporation Canada  •  +1 416 555 0100  •  www.acme-corporation.com",
        "Collin Powell · Senior Director of Engineering · Acme Corporation · Toronto, ON M5V 2T6 · collin.powell@acme.com",
        "Collin Powell ¦ Director ¦ Acme Corporation International ¦ M: +1 416 555 0100 ¦ E: collin.powell@acme.com",
    ])
    func longBarsAreStripped(_ bar: String) {
        #expect((bar as NSString).length > 100)
        #expect(EmailSplit.isPipeSignatureLine(bar))
        let body = "Thanks for the update.\n\n" + bar
        let s = EmailSplit.split(body)
        #expect(s.mine == "Thanks for the update.")
        #expect(s.signature == bar)
        expectInvariants(body, s)
    }

    @Test func nameAndTitleAboveABarJoinTheSignature() {
        let sig = "Collin Powell\nSenior Director, Platform\nAcme Corp  |  M5V 2T6  |  collin@acme.com"
        for prose in ["Sounds good, see you Friday.", ""] {
            let body = prose.isEmpty ? sig : prose + "\n\n" + sig
            let s = EmailSplit.split(body)
            #expect(s.mine == prose)
            #expect(s.signature == sig)
            expectInvariants(body, s)
        }
        let closing = "Thanks for the notes.\n\nBest,\ncollin powell  |  Acme  |  collin@acme.com"
        let c = EmailSplit.split(closing)
        #expect(c.mine == "Thanks for the notes.")
        #expect(c.signature.hasPrefix("Best,"))
    }

    @Test func singleEnterAbovePipeBarStillStripsSignature() {
        let bar = "collin powell  |  Acme Corp  |  M5V 2T6  |  collin@acme.com"
        let body = "Sounds good, see you at 2pm.\n" + bar
        let s = EmailSplit.split(body)
        #expect(s.mine == "Sounds good, see you at 2pm.")
        #expect(s.signature == bar)
        #expect(WritingRules.checkLocalRules(in: s.mine).isEmpty)
        expectInvariants(body, s)
    }

    @Test func twoSegmentBars() {
        #expect(EmailSplit.isPipeSignatureLine("Collin Powell | collin@acme.com"))
        #expect(EmailSplit.isPipeSignatureLine("Collin Powell, Director • +1 416 555 0100"))
        #expect(!EmailSplit.isPipeSignatureLine("Collin Powell | Acme Corp"))
    }

    @Test(arguments: [
        "| Name | Email |\n| --- | --- |\n| Dan | dan@x.com |",
        "Name | Email\n--- | ---\nDan | dan@x.com",
        "Hi Sam,\n\nPlease use the a | b syntax, or email dan@x.com about it.",
        "Hi Sam,\n\nWe can pick option A | option B | option C, which do you prefer?",
        "Hi Sam,\n\nI sent the deck to dan@x.com | can you check it?",
        "Hi Sam,\n\nThe filter is status | grep error | wc -l and it prints 10001",
    ])
    func tablesAndProseAreNotEaten(_ body: String) {
        let s = EmailSplit.split(body)
        #expect(s.signature.isEmpty, "split off: \(s.signature.debugDescription)")
        #expect(s.mine == body)
        expectInvariants(body, s)
    }
}
