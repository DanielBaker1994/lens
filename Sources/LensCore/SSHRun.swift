import Foundation

/// ssh.ini `[run]` and SSH to server…'s "Then run" box: what is typed into each pane once the server's prompt shows.
/// Usage: `SSHRun.commands("cd /tmp | tail -f log", panes: 3)` → ["cd /tmp", "tail -f log", nil]
///
///     [run]
///     prod*  = sudo -iu appsvc | tail -f /var/log/app.log   # ` | ` = per pane: pane 1 | pane 2 …
///     uat    = cd /srv/app                                  # one command = every pane
///     prompt = [$#%>❯] ?$                                    # "logged in" (the default)
public enum SSHRun {
    /// The prompt regex (an ICU regex, matched against the cursor line only): ends in `$ # % >`, maybe a space.
    public static let defaultPrompt = "[$#%>❯] ?$"
    /// How long a pane may take to show the prompt (a [pam] password, a one-time code): then nothing is typed.
    public static let timeout: TimeInterval = 60

    /// The line split per pane: on a `|` with whitespace (or the line's start / end) on both sides, so `a|b` and
    /// `a || b` stay one command. Parts are trimmed; an empty part is an empty string.
    public static func parts(_ line: String) -> [String] {
        let c = Array(line)
        var out: [String] = [], cur = ""
        for i in c.indices {
            let blankBefore = i == 0 || c[i - 1] == " " || c[i - 1] == "\t"
            let blankAfter = i == c.count - 1 || c[i + 1] == " " || c[i + 1] == "\t"
            if c[i] == "|", blankBefore, blankAfter { out.append(cur); cur = "" } else { cur.append(c[i]) }
        }
        out.append(cur)
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The command for each of `panes` panes (nil = type nothing there): one command goes to every pane; several go
    /// one per pane in order, extra panes get nothing, extra commands are dropped. An empty line types nothing.
    public static func commands(_ line: String, panes: Int) -> [String?] {
        guard panes > 0 else { return [] }
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return Array(repeating: nil, count: panes) }
        let p = parts(t)
        if p.count == 1 { return Array(repeating: p[0], count: panes) }
        return (0..<panes).map { $0 < p.count && !p[$0].isEmpty ? p[$0] : nil }
    }

    /// How long a typed "Then run" is carried over to the next login on that server (a one-off command must not linger).
    public static let rememberedTTL: TimeInterval = 24 * 3600

    /// The "Then run" box when the form opens on `host`: the last value typed for it (even empty) when `remembered` holds it
    /// (the caller passes only fresh ones: `HistoryStore.freshSSHRun`), else its `[run]` line.
    public static func prefill(host: String, remembered: [String: String], configured: String?) -> String {
        remembered[key(host)] ?? configured ?? ""
    }

    /// History's key for a server: lowercased, as ssh_config compares names.
    public static func key(_ host: String) -> String { host.trimmingCharacters(in: .whitespaces).lowercased() }
}

/// ssh.ini `[ssh]`: extra options per server, split shell-style and checked so no word can become a host or a
/// remote command. Usage: `SSHFlags.split("-o 'A=b c' -J bastion")`, `SSHFlags.problems(words)`
public enum SSHFlags {
    /// ssh options without a value (OpenSSH 9).
    public static let flagLetters: Set<Character> = Set("46AaCfGgKkMNnqsTtVvXxYy")
    /// ssh options that take a value: attached (`-p2222`) or the next word (`-p 2222`).
    public static let valueLetters: Set<Character> = Set("BbcDEeFIiJLlmOoPpQRSWw")

    /// Words as a POSIX shell splits them: whitespace separates, `'…'` is literal, `"…"` keeps spaces (`\` escapes
    /// `"` `\` `$` `` ` `` inside), `\` outside quotes escapes the next character. nil = an unclosed quote.
    public static func split(_ text: String) -> [String]? {
        var words: [String] = [], cur = "", inWord = false
        var it = Array(text).makeIterator()
        while let ch = it.next() {
            switch ch {
            case "'":
                inWord = true
                var closed = false
                while let n = it.next() { if n == "'" { closed = true; break }; cur.append(n) }
                if !closed { return nil }
            case "\"":
                inWord = true
                var closed = false
                while let n = it.next() {
                    if n == "\"" { closed = true; break }
                    if n == "\\" {
                        guard let e = it.next() else { return nil }
                        if !"\"\\$`".contains(e) { cur.append("\\") }
                        cur.append(e)
                    } else { cur.append(n) }
                }
                if !closed { return nil }
            case "\\":
                inWord = true
                if let e = it.next() { cur.append(e) }
            case " ", "\t", "\n", "\r":
                if inWord { words.append(cur); cur = ""; inWord = false }
            default:
                inWord = true
                cur.append(ch)
            }
        }
        if inWord { words.append(cur) }
        return words
    }

    /// What is wrong with the words, one line each; empty = every word is an option or an option's value.
    public static func problems(_ words: [String]) -> [String] {
        var out: [String] = []
        var i = 0
        while i < words.count {
            let w = words[i]
            i += 1
            guard w.hasPrefix("-"), w.count > 1, w != "--" else {
                out.append(w == "--"
                    ? "`--` ends ssh's options: the next word would be the server"
                    : "`\(w)` is not an option: ssh would take it as the server or a command")
                continue
            }
            var letters = Array(w.dropFirst())
            while let l = letters.first {
                letters.removeFirst()
                if flagLetters.contains(l) { continue }
                guard valueLetters.contains(l) else { out.append("`-\(l)` (in `\(w)`) is not an ssh option"); break }
                if letters.isEmpty {
                    if i < words.count { i += 1 } else { out.append("`-\(l)` needs a value") }
                }
                break   // the rest of the word is the value
            }
        }
        return out
    }

    /// One `[ssh]` value: its words and what is wrong with them (unclosed quote included).
    public static func check(_ value: String) -> (words: [String], problems: [String]) {
        guard let words = split(value) else { return ([], ["an unclosed quote in `\(value)`"]) }
        return (words, problems(words))
    }
}
