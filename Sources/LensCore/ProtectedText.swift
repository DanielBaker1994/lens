import Foundation

/// Text that is never prose, which the local live checker's grammar rules skip: links, email addresses, paths, Jira keys, code,
/// `[text](link)`, `<tags>`, table rows, `@First Last`. Names and identifiers are not in it ("APIs was down" is still grammar).
/// (The Apple FM fix that put protected words back is gone with Apple FM.) Usage: `ProtectedText.grammarRanges(in: text)`
public enum ProtectedText {
    /// Text that is never prose (links, emails, paths, code, @mentions, Markdown links / tags / tables): grammar rules
    /// skip it. Names and identifiers are not in it: "APIs was down" and "me and Sam" are still grammar.
    public static func grammarRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
        var out = entityRanges(ns, text: text, full: full)
        for re in nonProse { for m in re.matches(in: text, range: full) { out.append(m.range) } }
        return out
    }

    /// Links, email addresses, paths, Jira keys: every occurrence.
    private static func entityRanges(_ ns: NSString, text: String, full: NSRange) -> [NSRange] {
        var out: [NSRange] = []
        for e in Entities.detect(text) {
            var search = full
            while search.length > 0 {
                let hit = ns.range(of: e.value, range: search)
                guard hit.location != NSNotFound else { break }
                out.append(hit)
                let next = NSMaxRange(hit)
                search = NSRange(location: next, length: ns.length - next)
            }
        }
        return out
    }

    /// Multi-word spans whose inner words look like prose.
    private static let nonProse: [NSRegularExpression] = [
        #"```[\s\S]*?```"#,                                         // fenced code
        #"`[^`\n]+`"#,                                              // inline code
        #"!?\[[^\]\n]*\]\([^)\n]*\)"#,                              // [text](link), ![alt](src)
        #"<[^<>\n]{1,200}>"#,                                       // <tags>, <autolinks>
        #"^[ \t]*\|.*\|[ \t]*$"#,                                   // Markdown table rows
        #"(?<![\w.%+-])@[\p{L}0-9._-]+(?:[ \x{00A0}]\p{Lu}[\p{L}'’-]*){0,2}"#,   // @handle, @First Last
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }
}
