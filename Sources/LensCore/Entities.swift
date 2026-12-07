import Foundation

/// Things in text that have actions: file paths (POSIX, ~, UNC), URLs, Jira keys, email addresses.
/// Usage: `Entities.detect("see /Users/me/a.pdf and PAY-12")` → [.path, .jira]
public enum EntityKind: String, Sendable, Codable, CaseIterable {
    case path, url, jira, email
}

public struct Entity: Sendable, Equatable, Codable, Hashable {
    public let kind: EntityKind
    public let value: String
    public init(_ kind: EntityKind, _ value: String) { self.kind = kind; self.value = value }

    public var isUNC: Bool { kind == .path && value.hasPrefix("\\\\") }

    /// What `open` should get: ~ expanded, `\\server\share\x` → smb://server/share/x.
    public var target: String {
        switch kind {
        case .path:
            if value.hasPrefix("\\\\") {
                let parts = value.dropFirst(2).split(separator: "\\").map(String.init)
                let enc = parts.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }
                return "smb://" + enc.joined(separator: "/")
            }
            if value.hasPrefix("~") { return NSString(string: value).expandingTildeInPath }
            return value
        case .email: return "mailto:" + value
        default: return value
        }
    }
}

public enum Entities {
    /// Balanced "(…)" stays in the URL (Wikipedia's `Swift_(programming_language)`); a closing one alone ends it.
    private static let url = try! NSRegularExpression(pattern: #"(?:https?|file|smb)://(?:[^\s<>"'`()\]}]|\([^\s<>"'`()]*\))+"#)
    private static let email = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)
    private static let unc = try! NSRegularExpression(pattern: #"\\\\[\w.$-]+(?:\\[^\\\s<>"|?*]+)+"#)
    /// ~/x or /a/b (two segments or more), not preceded by a word char, ':' or '/' (so not inside a URL or "and/or").
    /// A segment may hold shell-escaped spaces (`My\ Docs`).
    private static let path = try! NSRegularExpression(pattern: #"(?<![\w:/.~])(?:~(?:/(?:[\w.@%+~-]|\\ )+)+|(?:/(?:[\w.@%+~-]|\\ )+){2,})/?"#)
    /// A quoted path may hold spaces, parentheses, anything but the quote: "/Users/me/Q3 Report (final).pdf".
    private static let quotedPath = try! NSRegularExpression(pattern: #"(?<=")(?:~|/[^/"\n]+)(?:/[^/"\n]+)+/?(?=")|(?<=')(?:~|/[^/'\n]+)(?:/[^/'\n]+)+/?(?=')"#)
    private static let jira = try! NSRegularExpression(pattern: #"\b[A-Z][A-Z0-9]{1,9}-[1-9][0-9]{0,6}\b"#)
    /// Words that look like Jira keys but are not.
    private static let notJira: Set<String> = [
        "UTF", "ISO", "SHA", "RFC", "COVID", "MP", "MPEG", "AES", "RSA", "TLS", "SSL", "IPV", "IP",
        "WIN", "X", "GPT", "H", "PDF", "HTTP", "HTTPS", "S3", "EC", "PR", "Q1", "Q2", "Q3", "Q4",
        "H1", "H2", "V1", "V2", "OS", "CPU", "GPU", "RAM", "USB", "HDMI", "SSH", "TCP", "UDP",
        "DNS", "SQL", "AWS", "GCP", "K8S", "MD",
    ]

    public static func detect(_ text: String) -> [Entity] {
        let ns = text as NSString
        var taken: [NSRange] = []
        var found: [(Int, Entity)] = []
        func scan(_ re: NSRegularExpression, _ kind: EntityKind, unescape: Bool = false, accept: (String) -> Bool = { _ in true }) {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if taken.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
                var v = ns.substring(with: m.range)
                while let last = v.last, ".,;:!?".contains(last) { v.removeLast() }
                if unescape { v = v.replacingOccurrences(of: "\\ ", with: " ") }
                guard !v.isEmpty, accept(v) else { continue }
                taken.append(m.range)
                found.append((m.range.location, Entity(kind, v)))
            }
        }
        scan(url, .url)
        scan(email, .email)
        scan(unc, .path)
        scan(quotedPath, .path)
        scan(path, .path, unescape: true)
        scan(jira, .jira) { v in
            let project = v.split(separator: "-").first.map(String.init) ?? ""
            return !notJira.contains(project)
        }
        var seen = Set<Entity>()
        return found.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0).inserted }
    }
}
