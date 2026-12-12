import Foundation

/// The built-in actions: every one is tied to the app in front, or to what is selected / under the mouse there.
/// Copy one into ~/external/lens/settings.toml (same id) to change it, or add `enabled = false`.
public enum DefaultActions {
    public static let browserIDs = ["com.google.Chrome", "com.microsoft.edgemac", "com.apple.Safari", "com.brave.Browser"]
    public static let mailAppIDs = ["com.microsoft.Outlook"]
    public static let terminalIDs = ["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2", Rex.bundleID]
    public static let outlookWebURLPattern = #"outlook\.(?:live|office|office365|cloud)\.com|outlook\.office365\.us|outlook\.cloud\.microsoft"#
    public static let webmailURLPattern = outlookWebURLPattern + #"|mail\.google\.com"#

    static let emailApps = "[" + (mailAppIDs + browserIDs).map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let reviewApps = "[" + (mailAppIDs + browserIDs + ["Cisco-Systems.Spark"]).map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let browsers = "[" + browserIDs.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let grammarFastApps = "[" + GrammarFast.appIDs.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let terminals = "[" + terminalIDs.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let outlookWebURLTOML = outlookWebURLPattern.replacingOccurrences(of: "\\", with: "\\\\")
    static let webmailURLTOML = webmailURLPattern.replacingOccurrences(of: "\\", with: "\\\\")
    public static let emailHTMLRun = "mdgen email {file} {base} --no-clipboard"
    static let rewriteEmail = #"mdgen polish {file} --note 'fix spelling, grammar, and light phrasing/clarity as asked (no instruction = fix grammar & spelling and lightly polish clarity while preserving meaning and voice): '{input}'; goes back into an email/message box: body only, no front matter or subject'"#
    static let rewriteWebex = #"mdgen polish {file} --note 'fix spelling, grammar, and light phrasing/clarity as asked (no instruction = fix grammar & spelling and lightly polish clarity): '{input}'; a Webex chat message, not an email: keep the markdown valid in Webex (lists, **bold**, `code`, ```blocks```, links); no greeting or sign-off added; body only, no front matter or subject'"#
    static let rewriteAsk = "Press ⏎ to fix & polish, or add an optional note"
    static let rewritePlaceholder = "⏎ alone = fix grammar & polish (Haiku) · or type a note"
    static let draftReply = #"mdgen polish {file} --note 'the file has # MY NOTES and # THREAD (context, do not rewrite); write the full reply in my voice from MY NOTES using THREAD only for names and facts; replace the entire file with ONLY the reply body (no MY NOTES or THREAD sections, no quoted thread, no front matter or subject)'"#

    /// True when the URL's host is an Outlook Web host.
    public static func isOutlookWebURL(_ url: String) -> Bool {
        guard let host = URL(string: url)?.host?.lowercased() else { return false }
        return host.range(of: #"^(?:"# + outlookWebURLPattern + #")$"#, options: .regularExpression) != nil
    }

    /// A stand-in webmail URL from a browser window title ("Mail - Me - Outlook", "Inbox - me@x.com - Gmail") for when
    /// the page's own URL can't be read; nil for other titles.
    public static func webmailURL(fromTitle title: String?) -> String? {
        guard let t = title?.lowercased() else { return nil }
        if t.range(of: #"\boutlook\b"#, options: .regularExpression) != nil { return "https://outlook.office.com/mail/" }
        if t.range(of: #"\bgmail\b"#, options: .regularExpression) != nil { return "https://mail.google.com/mail/" }
        return nil
    }

    /// True when the frontmost app + URL is an email context (Outlook desktop or Outlook Web/Gmail).
    public static func isEmailContext(bundleID: String, url: String?) -> Bool {
        if mailAppIDs.contains(bundleID) { return true }
        guard browserIDs.contains(bundleID), let url else { return false }
        return url.range(of: webmailURLPattern, options: .regularExpression) != nil
    }

    /// The palette row that opens the Review Drawer: "Review 4 issues" (the count is filled in when the palette opens).
    public static let reviewIssuesRun = "lens:review-issues"
    public static func reviewTitle(_ n: Int) -> String { "Review \(n) issue\(n == 1 ? "" : "s")" }

    /// The terminal row that opens a Rex session of ssh blocks ("SSH to server…"); typing a server's name finds it.
    public static let sshSpaceRun = "lens:ssh-space"

    public static let toml = """
    # ---- Email: Outlook desktop, Outlook Web, and Gmail ----

    [[action]]
    id = "review-issues"
    title = "Review issues"
    icon = "text.badge.checkmark"
    keywords = ["review", "issues", "grammar", "spelling", "typo", "check", "drawer", "fix"]
    apps = \(reviewApps)
    url = "\(webmailURLTOML)"
    needs = "writing-issues"
    priority = 20
    run = "lens:review-issues"

    [[action]]
    id = "fix-grammar-email"
    title = "Fix grammar & spelling · Apple FM"
    icon = "checkmark.circle"
    keywords = ["grammar", "spell", "spelling", "typo", "proofread", "apple", "fm", "local", "outlook", "email"]
    apps = \(emailApps)
    url = "\(webmailURLTOML)"
    input = "selection-or-field"
    role = "AXTextArea"
    run = "lens:apple-fm-grammar"
    output = "replace"
    mine_only = true
    keep_lines = true
    html_run = "\(emailHTMLRun)"
    ok_exit = [0, 4]

    [[action]]
    id = "rewrite-email"
    ask_optional = true
    title = "Fix & polish writing · Haiku"
    icon = "sparkles"
    keywords = ["polish", "rewrite", "grammar", "spell", "haiku", "improve", "clean", "outlook", "email"]
    apps = \(emailApps)
    url = "\(webmailURLTOML)"
    input = "selection-or-field"
    role = "AXTextArea"
    ask = "\(rewriteAsk)"
    ask_placeholder = "\(rewritePlaceholder)"
    run = "\(rewriteEmail)"
    output = "replace"
    mine_only = true
    html_run = "\(emailHTMLRun)"
    ok_exit = [0, 4]

    [[action]]
    id = "draft-reply"
    title = "Draft reply from notes"
    icon = "arrowshape.turn.up.left"
    keywords = ["reply", "draft", "notes", "email", "outlook"]
    apps = \(emailApps)
    url = "\(webmailURLTOML)"
    input = "field"
    role = "AXTextArea"
    run = "\(draftReply)"
    output = "replace"
    mine_only = true
    reply_context = true
    html_run = "\(emailHTMLRun)"
    ok_exit = [0, 4]

    [[action]]
    id = "paste-md-outlook"
    title = "Paste Markdown as formatted email"
    icon = "doc.on.clipboard"
    keywords = ["paste", "markdown", "md", "html", "format", "outlook"]
    apps = \(emailApps)
    url = "\(outlookWebURLTOML)"
    input = "clipboard"
    role = "AXTextArea"
    clipboard_markdown = true
    run = "lens:paste-md-outlook"
    output = "replace"
    preview = false
    html_run = "\(emailHTMLRun)"

    [[action]]
    id = "paste-table-outlook"
    title = "Paste clipboard as table"
    icon = "tablecells"
    keywords = ["paste", "table", "tsv", "csv", "html", "format", "outlook", "grid", "columns"]
    apps = \(emailApps)
    url = "\(outlookWebURLTOML)"
    input = "clipboard"
    role = "AXTextArea"
    clipboard_table = true
    run = "lens:paste-table-outlook"
    output = "replace"
    preview = false

    [[action]]
    id = "strip-formatting"
    title = "Strip formatting"
    icon = "eraser"
    keywords = ["strip", "plain", "text", "clear", "formatting", "font", "aptos", "bold", "underline", "shadow", "reset", "style", "clean", "outlook"]
    apps = \(emailApps)
    url = "\(webmailURLTOML)"
    input = "selection-or-field"
    role = "AXTextArea"
    run = "lens:strip-formatting"
    output = "replace"
    mine_only = true
    keep_lines = true
    preview = false

    [[action]]
    id = "email-file-set"
    title = "Attach a file set…"
    icon = "paperclip"
    keywords = ["attach", "set", "files", "group", "drag", "outlook", "email"]
    apps = \(emailApps)
    url = "\(webmailURLTOML)"
    needs = "file-sets"
    priority = 10
    pick = "lens:file-sets"
    run = "lens:file-set-open"

    # any web page but webmail (email-file-set covers that): drag a set's files into an upload box, a chat, a ticket
    [[action]]
    id = "browser-file-set"
    title = "Drag a file set into this page…"
    icon = "paperclip"
    keywords = ["attach", "set", "files", "group", "drag", "drop", "upload", "chrome", "browser"]
    apps = \(browsers)
    not_url = "\(webmailURLTOML)"
    needs = "file-sets"
    pick = "lens:file-sets"
    run = "lens:file-set-open"

    # ---- Webex (token-free local actions) ----

    [[action]]
    id = "webex-fix-grammar"
    title = "Fix grammar & spelling · Apple FM"
    icon = "checkmark.circle"
    keywords = ["grammar", "spell", "spelling", "typo", "proofread", "apple", "fm", "local", "webex"]
    apps = ["Cisco-Systems.Spark"]
    input = "selection-or-field"
    run = "lens:apple-fm-grammar"
    output = "replace"
    keep_lines = true
    ok_exit = [0, 4]

    [[action]]
    id = "webex-rewrite"
    ask_optional = true
    title = "Fix & polish writing · Haiku"
    icon = "sparkles"
    keywords = ["polish", "rewrite", "grammar", "spell", "haiku", "improve", "clean", "markdown", "webex"]
    apps = ["Cisco-Systems.Spark"]
    input = "selection-or-field"
    ask = "\(rewriteAsk)"
    ask_placeholder = "\(rewritePlaceholder)"
    run = "\(rewriteWebex)"
    output = "replace"
    ok_exit = [0, 4]

    [[action]]
    id = "webex-attach"
    title = "Attach recent file to this chat…"
    icon = "paperclip"
    keywords = ["webex", "attach", "share", "upload", "recent", "file"]
    apps = ["Cisco-Systems.Spark"]
    pick = "lens:recent-files"
    run = "lens:webex-attach-here"

    # ---- Terminals (detected paths: selection, AX line under mouse, or cwd-resolved filename) ----

    [[action]]
    id = "terminal-mark-files"
    title = "Mark files on screen…"
    icon = "checklist"
    keywords = ["mark", "select", "pick", "files", "set", "group", "ls", "glob", "collect"]
    apps = \(terminals)
    needs = "screen-files"
    priority = 10
    run = "lens:mark-files"

    [[action]]
    id = "terminal-scp-up"
    title = "SCP local → remote"
    icon = "arrow.up.doc"
    keywords = ["scp", "ssh", "upload", "send", "server", "files", "put", "copy", "local", "remote"]
    apps = \(terminals)
    needs = "local-screen-files"
    priority = 9
    run = "lens:mark-upload"

    [[action]]
    id = "terminal-scp-down"
    title = "SCP remote → local"
    icon = "arrow.down.doc"
    keywords = ["scp", "ssh", "fetch", "download", "server", "files", "get", "pull", "copy", "remote", "local"]
    apps = \(terminals)
    needs = "download-ready"
    priority = 8
    run = "lens:mark-download"

    [[action]]
    id = "terminal-ssh-space"
    title = "SSH to server…"
    icon = "rectangle.split.1x2"
    keywords = ["ssh", "connect", "login", "server", "shell", "panes", "space", "workspace", "rex", "split"]
    apps = \(terminals)
    run = "lens:ssh-space"

    # ---- Finder (selected files) ----

    [[action]]
    id = "finder-scp"
    title = "SCP local → remote"
    icon = "arrow.up.doc"
    keywords = ["scp", "ssh", "upload", "send", "server", "copy", "local", "remote"]
    apps = ["com.apple.finder"]
    input = "files"
    run = "lens:mark-upload"

    [[action]]
    id = "finder-eml"
    title = "Open Markdown as Outlook draft"
    icon = "envelope.badge"
    keywords = ["email", "mdgen", "outlook", "draft", "eml", "markdown"]
    apps = ["com.apple.finder"]
    input = "files"
    file_ext = ["md", "markdown"]
    run = "for f in {files}; do case \\"$f\\" in *.md|*.markdown) b=\\"${f%.*}\\"; mdgen email \\"$f\\" \\"$b\\" --open --no-clipboard && echo \\"draft: $b.eml\\";; *) echo \\"skipped (not Markdown): $f\\";; esac; done; [ -d '/Applications/Microsoft Outlook.app' ] || open -R \\"$b.eml\\""
    output = "show"

    [[action]]
    id = "finder-add-to-set"
    title = "Add selected files to a set…"
    icon = "folder.badge.plus"
    keywords = ["set", "group", "mark", "collect", "files", "attach", "later"]
    apps = ["com.apple.finder"]
    input = "files"
    run = "lens:file-set-add"

    # ---- Anywhere (detected Jira key) ----

    [[action]]
    id = "jira-open"
    title = "Open Jira {entity}"
    icon = "ticket"
    keywords = ["jira", "ticket", "issue", "open"]
    entity = "jira"
    needs = "jira_url"
    run = "[ -n \\"$LENS_JIRA_URL\\" ] || { echo 'set jira_url in ~/external/lens/settings.toml'; exit 1; }; open \\"$LENS_JIRA_URL/browse/\\"{entity}"

    # ---- Grammar fast…: paste a block, Haiku polishes it headless, the result lands on the clipboard ----

    [[action]]
    id = "\(GrammarFast.actionID)"
    title = "\(GrammarFast.title)"
    icon = "wand.and.sparkles"
    keywords = ["grammar", "fast", "polish", "fix", "spelling", "paste", "clipboard", "haiku"]
    apps = \(grammarFastApps)
    run = "\(GrammarFast.run)"
    """
}
