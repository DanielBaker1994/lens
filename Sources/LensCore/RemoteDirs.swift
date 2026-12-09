import Foundation

/// Tab completion of a server folder typed in the upload / download folder step (from the old VM work, 2862bf0).
/// Usage: `RemoteDirs.complete(typed: "/tmp/len", listing: ["lensA/", "x"], dirsOnly: true)` → ("/tmp/lensA/", ["/tmp/lensA/"])
public enum RemoteDirs {
    /// Splits typed text for completion: the folder to list (as typed, up to the last `/`) and the name prefix.
    public static func split(_ typed: String) -> (dir: String, prefix: String) {
        let t = typed == "~" ? "~/" : typed
        guard let slash = t.lastIndex(of: "/") else { return ("", t) }
        return (String(t[...slash]), String(t[t.index(after: slash)...]))
    }

    /// The command the remote shell runs to list `dir` (empty = the home folder), `~/` kept unquoted so it expands.
    public static func lsCommand(dir: String, hidden: Bool = false) -> String {
        let ls = hidden ? "ls -1pA" : "ls -1p"
        if dir.isEmpty { return ls }
        if dir == "~" || dir == "~/" { return "\(ls) -- ~/" }
        if dir.hasPrefix("~/") { return "\(ls) -- ~/\(Template.quote(String(dir.dropFirst(2))))" }
        return "\(ls) -- \(Template.quote(dir))"
    }

    /// Tab: the typed text extended by the longest common prefix of the matching names, and the matches as full paths.
    public static func complete(typed: String, listing: [String], dirsOnly: Bool) -> (text: String, candidates: [String]) {
        let (dir, prefix) = split(typed)
        let names = listing.filter { !$0.isEmpty && $0.hasPrefix(prefix) && (!dirsOnly || $0.hasSuffix("/")) }
        guard let first = names.first else { return (typed, []) }
        var common = first
        for n in names.dropFirst() {
            common = String(zip(common, n).prefix { $0 == $1 }.map(\.0))
        }
        return (dir + (common.count > prefix.count ? common : prefix), names.map { dir + $0 })
    }
}
