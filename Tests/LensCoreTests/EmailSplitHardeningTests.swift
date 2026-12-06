import Foundation
import Testing
@testable import LensCore

/// `mine` must be the exact UTF-16 prefix of `body` that ContextCapture selects, and nothing may be lost or invented:
/// body == mine + whitespace + signature + whitespace + rest.
private func expectInvariants(_ body: String, _ s: EmailSplit.Parts, sourceLocation: SourceLocation = #_sourceLocation) {
    let ns = body as NSString
    #expect(s.mineLength == (s.mine as NSString).length, sourceLocation: sourceLocation)
    #expect(s.mineLength <= ns.length, sourceLocation: sourceLocation)
    #expect(Array(ns.substring(to: min(s.mineLength, ns.length)).utf16) == Array(s.mine.utf16), sourceLocation: sourceLocation)
    #expect(Array(body.utf16).suffix(s.rest.utf16.count) == ArraySlice(s.rest.utf16), sourceLocation: sourceLocation)
    if !s.signature.isEmpty {
        let sigLoc = ns.range(of: s.signature, options: .backwards).location
        #expect(sigLoc != NSNotFound && sigLoc >= s.mineLength, sourceLocation: sourceLocation)
    }
    let squash = { (t: String) in String(t.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }) }
    #expect(squash(s.mine + s.signature + s.rest) == squash(body), sourceLocation: sourceLocation)
}

private let outlookThread = "________________________________\nFrom: Sam Lee <sam@x.com>\nSent: Friday, December 5, 2026 9:00 AM\nTo: Dan\nSubject: Re: plan\n\nOld text"

@Suite("EmailSplit · app footers")
struct EmailSplitAppFooterTests {
    @Test(arguments: [
        ("Sounds good, see you then.\n\nGet Outlook for iOS", "Get Outlook for iOS"),
        ("Thanks!\n\nGet Outlook for Android<https://aka.ms/ghei36>", "Get Outlook for Android<https://aka.ms/ghei36>"),
        ("Will do.\r\n\r\nGet <https://aka.ms/o0ukef> Outlook for Mac", "Get <https://aka.ms/o0ukef> Outlook for Mac"),
        ("Ok.\nGet Outlook for iOS", "Get Outlook for iOS"),
        ("On my way.\n\nSent from my iPhone", "Sent from my iPhone"),
        ("Approved.\n\nSent from my Verizon, Samsung Galaxy smartphone", "Sent from my Verizon, Samsung Galaxy smartphone"),
        ("Looks fine.\n\nSent from Mail for Windows", "Sent from Mail for Windows"),
    ])
    func footerIsNeverPartOfMine(_ body: String, _ footer: String) {
        let s = EmailSplit.split(body)
        #expect(!s.mine.contains("Outlook for") && !s.mine.contains("Sent from"))
        #expect(s.signature == footer)
        #expect(s.rest.isEmpty)
        expectInvariants(body, s)
    }

    @Test func footerAboveOutlookReplyThread() {
        let body = "On it.\n\nGet Outlook for iOS\n" + outlookThread
        let s = EmailSplit.split(body)
        #expect(s.mine == "On it.")
        #expect(s.signature == "Get Outlook for iOS")
        #expect(s.rest.hasPrefix("________________________________"))
        expectInvariants(body, s)
    }

    @Test func signOffThenFooter() {
        let body = "Can you send the deck?\n\nThanks,\nDan\n\nGet Outlook for iOS"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Can you send the deck?")
        #expect(s.signature == "Thanks,\nDan\n\nGet Outlook for iOS")
        expectInvariants(body, s)
    }

    @Test func emptyReplyWithOnlyAFooterLeavesNothingToRewrite() {
        let body = "\n\nGet Outlook for iOS\n" + outlookThread
        let s = EmailSplit.split(body)
        #expect(s.mine.isEmpty && s.mineLength == 0)
        #expect(s.signature.contains("Get Outlook for iOS"))
        #expect(s.rest.hasPrefix("____"))
        expectInvariants(body, s)

        let lone = EmailSplit.split("Sent from my iPhone")
        #expect(lone.mine.isEmpty && lone.signature == "Sent from my iPhone")
    }

    @Test func closingOnlyWithFooterKeepsTheClosingAsMine() {
        let body = "Best,\nDan\n\nGet Outlook for iOS"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Best,\nDan")
        #expect(s.signature == "Get Outlook for iOS")
        expectInvariants(body, s)
    }
}

@Suite("EmailSplit · confidentiality footers")
struct EmailSplitDisclaimerTests {
    static let notice = "CONFIDENTIALITY NOTICE: This email and any attachments are confidential and may be privileged. If you are not the intended recipient, please notify the sender and delete it."
    static let sentence = "This email and any attachments are confidential and intended solely for the addressee. If you are not the intended recipient, any disclosure or copying is strictly prohibited. Please notify the sender and delete this message."

    @Test func noticeAfterFullSignature() {
        let body = "Hi team,\n\nPlease find the Q3 numbers attached.\n\nBest,\nDaniel Baker\nStaff Engineer | Contoso Ltd.\n+1 (555) 123-4567\n\n" + Self.notice
        let s = EmailSplit.split(body)
        #expect(s.mine == "Hi team,\n\nPlease find the Q3 numbers attached.")
        #expect(s.signature.hasPrefix("Best,\nDaniel Baker"))
        #expect(s.signature.hasSuffix("delete it."))
        expectInvariants(body, s)
    }

    @Test func sentenceDisclaimerDirectlyAfterBody() {
        let body = "Quick note below.\n\n" + Self.sentence
        let s = EmailSplit.split(body)
        #expect(s.mine == "Quick note below.")
        #expect(s.signature == Self.sentence)
        expectInvariants(body, s)
    }

    @Test func multiParagraphIntendedOnlyFooterWithCRLF() {
        let footer = "This message is intended only for the use of the individual to which it is addressed and may contain information that is privileged and confidential.\r\n\r\nIf you have received this communication in error, please notify the sender and delete all copies. Unauthorized use is prohibited."
        let body = "Agreed, ship it.\r\n\r\nRegards,\r\nDan\r\n\r\n" + footer
        let s = EmailSplit.split(body)
        #expect(s.mine == "Agreed, ship it.")
        #expect(s.signature.hasPrefix("Regards,\r\nDan"))
        #expect(s.signature.hasSuffix("prohibited."))
        expectInvariants(body, s)
    }

    @Test func footerAppFooterAndDisclaimerTogether() {
        let body = "Yes, Friday works.\n\nGet Outlook for iOS\n\n" + Self.notice
        let s = EmailSplit.split(body)
        #expect(s.mine == "Yes, Friday works.")
        #expect(s.signature.hasPrefix("Get Outlook for iOS"))
        expectInvariants(body, s)
    }

    @Test(arguments: [
        "Hi,\n\nDisclaimer: I haven't tested this on Windows yet.\n\nLet me know.",
        "Hi Sam,\n\nThis email is intended only for the finance team, please don't forward it.\n\nThe budget is attached.",
        "Hi Sam,\n\nThis message is confidential and intended only for you. The budget is attached and the numbers are final.",
        "Notice: the office is closed on Friday.\n\nPlease plan accordingly.",
        "Hi all,\n\nConfidential: the reorg lands Monday. Please keep it quiet until then.",
    ])
    func ownProseAboutConfidentialityStaysMine(_ body: String) {
        let s = EmailSplit.split(body)
        #expect(s.signature.isEmpty, "split off: \(s.signature)")
        #expect(s.mine == body)
        expectInvariants(body, s)
    }
}

@Suite("EmailSplit · signature blocks")
struct EmailSplitSignatureTests {
    @Test(arguments: ["Best,", "Regards,", "Thanks,", "Cheers,", "Sincerely,", "Kind regards,", "Thanks!", "Best regards"])
    func closingWithNameOnNextLineOrAfterBlank(_ closing: String) {
        for gap in ["\n", "\n\n", "\r\n", "\r\n\r\n"] {
            let body = "Hi Priya,\n\nThe deck is attached.\n\n\(closing)\(gap)Daniel Baker"
            let s = EmailSplit.split(body)
            #expect(s.mine == "Hi Priya,\n\nThe deck is attached.", "closing \(closing) gap \(gap.debugDescription)")
            #expect(s.signature == "\(closing)\(gap)Daniel Baker")
            expectInvariants(body, s)
        }
    }

    @Test func sixLineCorporateSignature() {
        let sig = "Regards,\n\nDaniel Baker\nStaff Engineer\nContoso Ltd.\nM: +1 555 123 4567\ndaniel.baker@contoso.com\nhttps://contoso.com"
        let body = "Hi Priya,\n\nThe deck is attached.\n\n" + sig
        let s = EmailSplit.split(body)
        #expect(s.mine == "Hi Priya,\n\nThe deck is attached.")
        #expect(s.signature == sig)
        expectInvariants(body, s)
    }

    @Test func pipeSeparatedSignatureWithPronounsAndSingleNewline() {
        let sig = "Cheers,\nDan Baker (he/him)\nPlatform | Contoso\nwww.contoso.com"
        let body = "Merged, thanks for the quick review.\n" + sig
        let s = EmailSplit.split(body)
        #expect(s.mine == "Merged, thanks for the quick review.")
        #expect(s.signature == sig)
        expectInvariants(body, s)
    }

    @Test func nameAndContactBlockWithoutClosing() {
        let body = "See attached.\n\nDaniel Baker\nStaff Engineer, Contoso\n+44 20 7946 0958"
        let s = EmailSplit.split(body)
        #expect(s.mine == "See attached.")
        #expect(s.signature == "Daniel Baker\nStaff Engineer, Contoso\n+44 20 7946 0958")
        expectInvariants(body, s)
    }

    @Test(arguments: [
        "Sounds good.\n\nThanks,\nI'll send the deck tomorrow.",
        "Sounds good.\n\nCheers,\nwe should grab lunch soon",
        "Can we talk?\n\nCall me at +1 555 123 4567 when free.",
        "Hi Sam,\n\nsounds good, thx\n\nDan",
        "Thanks for the update.\n\nBest,",
        "Best,\nDaniel",
    ])
    func proseIsNotMistakenForASignature(_ body: String) {
        let s = EmailSplit.split(body)
        #expect(s.signature.isEmpty, "split off: \(s.signature)")
        #expect(s.mine == body)
        expectInvariants(body, s)
    }

    @Test func dashSignatureKeepsUpToEightLines() {
        let body = "Quick update.\n\n-- \nDaniel Baker\nStaff Engineer\nContoso\n+1 555 123 4567"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Quick update.")
        #expect(s.signature.hasPrefix("-- \nDaniel Baker"))
        expectInvariants(body, s)
    }
}

@Suite("EmailSplit · reply separators")
struct EmailSplitSeparatorTests {
    @Test(arguments: [
        ("Looks good.\n\n" + outlookThread, "Looks good."),
        ("Looks good.\r\n\r\n" + outlookThread.replacingOccurrences(of: "\n", with: "\r\n"), "Looks good."),
        ("Passt.\n\nVon: Sam Lee <sam@x.com>\nGesendet: Freitag, 5. Dezember 2026 09:00\nAn: Dan\nBetreff: Plan\n\nAlt", "Passt."),
        ("Parfait.\n\nDe : Sam Lee <sam@x.com>\nEnvoyé : vendredi 5 décembre 2026 09:00\nÀ : Dan\nObjet : plan\n\nAncien", "Parfait."),
        ("Vale.\r\n\r\nDe: Sam Lee <sam@x.com>\r\nEnviado: viernes, 5 de diciembre de 2026 9:00\r\nPara: Dan\r\nAsunto: plan\r\n\r\nViejo", "Vale."),
        ("Prima.\n\nVan: Sam Lee <sam@x.com>\nVerzonden: vrijdag 5 december 2026 09:00\nAan: Dan\nOnderwerp: plan", "Prima."),
        ("Sounds good.\n\nFrom: Sam Lee <sam@x.com> Sent: Friday, December 5, 2026 9:00 AM To: Dan Subject: Re: plan\nOld body", "Sounds good."),
    ])
    func threadStartsAtTheSeparator(_ body: String, _ mine: String) {
        let s = EmailSplit.split(body)
        #expect(s.mine == mine)
        #expect(!s.rest.isEmpty)
        #expect(s.uncertain == false)
        expectInvariants(body, s)
    }

    @Test func signatureAboveSeparatorIsSplitFromBothSides() {
        let body = "Approved, go ahead.\n\nThanks,\nDan\nStaff Engineer\n\n" + outlookThread
        let s = EmailSplit.split(body)
        #expect(s.mine == "Approved, go ahead.")
        #expect(s.signature == "Thanks,\nDan\nStaff Engineer")
        #expect(s.rest.hasPrefix("____"))
        expectInvariants(body, s)
    }

    @Test func proseFromLineIsStillMine() {
        let body = "De: lo que vi, todo bien.\nGracias"
        let s = EmailSplit.split(body)
        #expect(s.rest.isEmpty)
        expectInvariants(body, s)
    }
}

@Suite("EmailSplit · exact UTF-16 mineLength")
struct EmailSplitLengthTests {
    @Test(arguments: [
        "👋🏽 Hi Zoë,\r\n\r\nLooks good 👍\u{00A0}\r\n\r\nBest,\r\nDan\r\n\r\n" + outlookThread.replacingOccurrences(of: "\n", with: "\r\n"),
        "Zoe\u{301} — 確認しました 🇯🇵\n\nGet Outlook for iOS",
        "\n\n  hello there  \n\n",
        "Done ✅\u{2028}\u{2028}Sent from my iPhone",
        "𝒜 math-styled note\n\nCheers,\nDan 🚀\n\n" + EmailSplitDisclaimerTests.notice,
        "Hi,\n\nTabs\tand  spaces\t\n\n-- \nDan",
        "",
        "   ",
    ])
    func mineIsAnExactPrefix(_ body: String) {
        let s = EmailSplit.split(body)
        expectInvariants(body, s)
    }

    @Test func emojiCountsAsTwoUTF16Units() {
        let body = "Ship it 🚀\n\nGet Outlook for iOS"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Ship it 🚀")
        #expect(s.mineLength == 10)    // "Ship it " (8) + 🚀 (2 UTF-16 units)
        #expect(s.mine.count == 9)
    }

    @Test func trailingNonBreakingSpaceIsTrimmedButLeadingTextKept() {
        let body = "\n\nhello\u{00A0}\u{00A0}\n\n" + outlookThread
        let s = EmailSplit.split(body)
        #expect(s.mine == "\n\nhello")
        #expect(s.mineLength == 7)
    }
}
