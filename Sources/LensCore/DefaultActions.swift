import Foundation

/// The built-in actions: every one is tied to the app in front, or to what is selected / under the mouse there.
/// Copy one into ~/external/lens/settings.toml (same id) to change it, or add `enabled = false`.
public enum DefaultActions {
    public static let browserIDs = ["com.google.Chrome", "com.microsoft.edgemac", "com.apple.Safari", "com.brave.Browser"]
    public static let mailAppIDs = ["com.microsoft.Outlook", "com.apple.mail"]
    public static let outlookWebURLPattern = #"outlook\.(?:live|office|office365|cloud)\.com|outlook\.office365\.us|outlook\.cloud\.microsoft"#
    public static let webmailURLPattern = outlookWebURLPattern + #"|mail\.google\.com"#

    static let browsers = "[" + browserIDs.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let mailApps = "[" + mailAppIDs.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    static let outlookWebURLTOML = outlookWebURLPattern.replacingOccurrences(of: "\\", with: "\\\\")
    static let webmailURLTOML = webmailURLPattern.replacingOccurrences(of: "\\", with: "\\\\")
    static let terminals = #"["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2"]"#
    public static let emailHTMLRun = "mdgen email {file} {base} --no-clipboard"
    static let polish = #"mdgen polish {file} --note 'goes back into an email/message box: body only, no front matter or subject'"#
    static let grammar = #"mdgen polish {file} --note 'fix spelling, grammar and punctuation only; keep the wording, tone and length; body only, no front matter or subject'"#
    static let rewriteEmail = #"mdgen polish {file} --note 'rewrite: '{input}'; goes back into an email/message box: body only, no front matter or subject'"#
    static let rewriteWebex = #"mdgen polish {file} --note 'rewrite: '{input}'; a Webex chat message, not an email: keep the markdown valid in Webex (lists, **bold**, `code`, ```blocks```, links); no greeting or sign-off added; body only, no front matter or subject'"#
    static let rewritePlaceholder = "shorter, more direct, decline politely, push back on the date"
    static let draftReply = #"mdgen polish {file} --note 'the file has # MY NOTES and # THREAD (context, do not rewrite); write the full reply in my voice from MY NOTES using THREAD only for names and facts; replace the entire file with ONLY the reply body (no MY NOTES or THREAD sections, no quoted thread, no front matter or subject)'"#

    /// True when the URL's host is an Outlook Web host.
    public static func isOutlookWebURL(_ url: String) -> Bool {
        guard let host = URL(string: url)?.host?.lowercased() else { return false }
        return host.range(of: #"^(?:"# + outlookWebURLPattern + #")$"#, options: .regularExpression) != nil
    }

    /// True when the frontmost app + URL is an email context (Outlook/Mail desktop or Outlook Web/Gmail).
    public static func isEmailContext(bundleID: String, url: String?) -> Bool {
        if mailAppIDs.contains(bundleID) { return true }
        guard browserIDs.contains(bundleID), let url else { return false }
        return url.range(of: webmailURLPattern, options: .regularExpression) != nil
    }

    public static let toml = """
    # ---- email: Outlook Web / Gmail in a browser, Outlook and Mail on the Mac ----
    [[action]]
    id = "polish-email"
    title = "Polish this email"
    keywords = ["clean", "rewrite", "outlook", "agent", "preview"]
    apps = \(browsers)
    url = "\(webmailURLTOML)"
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(polish)"
    output = "replace"
    mine_only = true
    html_run = "mdgen email {file} {base} --no-clipboard"
    ok_exit = [0, 4]

    [[action]]
    id = "polish-email-desktop"
    title = "Polish this email"
    keywords = ["clean", "rewrite", "agent", "preview"]
    apps = \(mailApps)
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(polish)"
    output = "replace"
    mine_only = true
    html_run = "mdgen email {file} {base} --no-clipboard"
    ok_exit = [0, 4]

    [[action]]
    id = "polish-draft-eml"
    title = "Polish into an Outlook draft"
    keywords = ["clean", "rewrite", "eml", "mdgen"]
    apps = \(mailApps)
    input = "selection-or-field"
    role = "AXTextArea"
    mine_only = true
    run = "\(polish) ; mdgen email {file} {base} --open --no-clipboard && echo draft: {base}.eml"
    output = "show"
    ok_exit = [0, 4]

    # ---- Chrome ----
    [[action]]
    id = "chrome-tabs"
    title = "Switch to a tab or bookmark…"
    keywords = ["tab", "bookmark", "find", "open", "fzf"]
    apps = ["com.google.Chrome"]
    pick = "lens:chrome-tabs"
    run = "lens:chrome-open"

    # ---- Webex ----
    [[action]]
    id = "webex-files"
    title = "Files in a chat…"
    keywords = ["webex", "attachment", "download", "photo"]
    apps = ["Cisco-Systems.Spark"]
    needs = "webex"
    pick = "lens:webex-rooms"
    pick2 = "lens:webex-files"
    run = "lens:webex-download"

    [[action]]
    id = "webex-attach"
    title = "Attach a recent file to a chat…"
    keywords = ["webex", "attach", "share", "upload"]
    apps = ["Cisco-Systems.Spark"]
    needs = "webex"
    pick = "lens:recent-files"
    pick2 = "lens:webex-rooms"
    run = "lens:webex-attach"

    [[action]]
    id = "webex-polish"
    title = "Polish this message"
    keywords = ["clean", "rewrite", "grammar", "markdown", "webex"]
    apps = ["Cisco-Systems.Spark"]
    input = "selection-or-field"
    run = "mdgen polish {file} --note 'a Webex chat message, not an email: fix grammar and spelling, keep it short and in my voice; make the markdown render correctly in Webex (lists, **bold**, `code`, ```blocks```, links); no greeting or sign-off added; body only, no front matter or subject'"
    output = "replace"
    ok_exit = [0, 4]

    [[action]]
    id = "webex-rewrite"
    title = "Rewrite as…"
    keywords = ["rewrite", "tone", "shorter", "decline", "markdown", "webex"]
    apps = ["Cisco-Systems.Spark"]
    input = "selection-or-field"
    ask = "How should it change?"
    ask_placeholder = "\(rewritePlaceholder)"
    run = "\(rewriteWebex)"
    output = "replace"
    ok_exit = [0, 4]

    [[action]]
    id = "webex-connect"
    title = "Connect Webex"
    keywords = ["webex", "token", "chats", "files"]
    apps = ["Cisco-Systems.Spark"]
    needs = "!webex"
    run = "lens:webex-connect"

    [[action]]
    id = "fix-grammar-email"
    title = "Fix spelling and grammar"
    keywords = ["grammar", "spell", "typo", "outlook"]
    apps = \(browsers)
    url = "\(webmailURLTOML)"
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(grammar)"
    output = "replace"
    mine_only = true
    html_run = "mdgen email {file} {base} --no-clipboard"
    ok_exit = [0, 4]

    [[action]]
    id = "fix-grammar-email-desktop"
    title = "Fix spelling and grammar"
    keywords = ["grammar", "spell", "typo", "outlook"]
    apps = \(mailApps)
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(grammar)"
    output = "replace"
    mine_only = true
    html_run = "\(emailHTMLRun)"
    ok_exit = [0, 4]

    [[action]]
    id = "rewrite-email"
    title = "Rewrite as…"
    keywords = ["rewrite", "tone", "shorter", "decline", "outlook", "agent", "preview"]
    apps = \(browsers)
    url = "\(webmailURLTOML)"
    input = "selection-or-field"
    role = "AXTextArea"
    ask = "How should it change?"
    ask_placeholder = "\(rewritePlaceholder)"
    run = "\(rewriteEmail)"
    output = "replace"
    mine_only = true
    html_run = "\(emailHTMLRun)"
    ok_exit = [0, 4]

    [[action]]
    id = "rewrite-email-desktop"
    title = "Rewrite as…"
    keywords = ["rewrite", "tone", "shorter", "decline", "outlook", "agent", "preview"]
    apps = \(mailApps)
    input = "selection-or-field"
    role = "AXTextArea"
    ask = "How should it change?"
    ask_placeholder = "\(rewritePlaceholder)"
    run = "\(rewriteEmail)"
    output = "replace"
    mine_only = true
    html_run = "\(emailHTMLRun)"
    ok_exit = [0, 4]

    [[action]]
    id = "draft-reply"
    title = "Draft reply from my notes"
    keywords = ["reply", "draft", "notes", "email", "outlook", "agent", "preview"]
    apps = \(browsers)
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
    id = "draft-reply-desktop"
    title = "Draft reply from my notes"
    keywords = ["reply", "draft", "notes", "email", "outlook", "agent", "preview"]
    apps = \(mailApps)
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
    title = "Paste Markdown as Outlook formatting"
    keywords = ["paste", "markdown", "md", "html", "format", "outlook"]
    apps = \(browsers)
    url = "\(outlookWebURLTOML)"
    input = "clipboard"
    role = "AXTextArea"
    clipboard_markdown = true
    run = "lens:paste-md-outlook"
    output = "replace"
    preview = false
    html_run = "\(emailHTMLRun)"

    [[action]]
    id = "paste-md-outlook-desktop"
    title = "Paste Markdown as Outlook formatting"
    keywords = ["paste", "markdown", "md", "html", "format", "outlook"]
    apps = \(mailApps)
    input = "clipboard"
    role = "AXTextArea"
    clipboard_markdown = true
    run = "lens:paste-md-outlook"
    output = "replace"
    preview = false
    html_run = "\(emailHTMLRun)"

    # ---- paths (selected, or under the mouse) ----
    [[action]]
    id = "path-open"
    title = "Open {entity}"
    entity = "path"
    path_scope = "openable"
    run = "open {target}"

    [[action]]
    id = "path-reveal"
    title = "Reveal in Finder: {entity}"
    entity = "path"
    path_scope = "local"
    run = "open -R {target}"

    [[action]]
    id = "path-outlook"
    title = "Attach {entity} to Outlook"
    keywords = ["outlook", "email", "mail", "attach", "draft"]
    apps = \(terminals)
    entity = "path"
    path_scope = "local"
    run = "lens:outlook-attach"

    [[action]]
    id = "path-webex"
    title = "Attach {entity} to Webex…"
    keywords = ["webex", "attach", "share"]
    entity = "path"
    path_scope = "local"
    needs = "webex"
    pick = "lens:webex-rooms"
    run = "lens:webex-attach"

    [[action]]
    id = "path-scp-down"
    title = "Download {entity} via scp…"
    keywords = ["scp", "ssh", "fetch"]
    entity = "path"
    path_scope = "remote"
    pick = "lens:ssh-hosts"
    run = "lens:scp-down"
    output = "show"

    [[action]]
    id = "path-scp-up"
    title = "Send {entity} via scp…"
    keywords = ["scp", "ssh", "upload"]
    entity = "path"
    path_scope = "local"
    pick = "lens:ssh-hosts"
    ask = "Folder on the server"
    ask_default = "~"
    run = "lens:scp-up"
    output = "show"

    [[action]]
    id = "jira-open"
    title = "Open Jira {entity}"
    entity = "jira"
    needs = "jira_url"
    run = "[ -n \\"$LENS_JIRA_URL\\" ] || { echo 'set jira_url in ~/external/lens/settings.toml'; exit 1; }; open \\"$LENS_JIRA_URL/browse/\\"{entity}"

    # ---- Finder: the selected files ----
    [[action]]
    id = "finder-scp"
    title = "Send selected files via scp…"
    keywords = ["scp", "ssh", "upload"]
    apps = ["com.apple.finder"]
    input = "files"
    pick = "lens:ssh-hosts"
    ask = "Folder on the server"
    ask_default = "~"
    run = "lens:scp-up"
    output = "show"

    [[action]]
    id = "finder-webex"
    title = "Attach selected files to Webex…"
    keywords = ["webex", "attach", "share"]
    apps = ["com.apple.finder"]
    needs = "webex"
    input = "files"
    pick = "lens:webex-rooms"
    run = "lens:webex-attach"

    [[action]]
    id = "finder-outlook"
    title = "Attach selected files to Outlook"
    keywords = ["outlook", "email", "mail", "attach", "draft"]
    apps = ["com.apple.finder"]
    input = "files"
    run = "lens:outlook-attach"

    [[action]]
    id = "finder-eml"
    title = "Make Outlook draft from Markdown"
    keywords = ["email", "mdgen", "outlook", "draft", "eml"]
    apps = ["com.apple.finder"]
    input = "files"
    file_ext = ["md", "markdown"]
    run = "for f in {files}; do case \\"$f\\" in *.md|*.markdown) b=\\"${f%.*}\\"; mdgen email \\"$f\\" \\"$b\\" --open --no-clipboard && echo \\"draft: $b.eml\\";; *) echo \\"skipped (not Markdown): $f\\";; esac; done; [ -d '/Applications/Microsoft Outlook.app' ] || open -R \\"$b.eml\\""
    output = "show"

    [[action]]
    id = "terminal-webex-code"
    title = "Share to Webex as code…"
    keywords = ["webex", "code", "share", "snippet", "paste"]
    apps = \(terminals)
    needs = "webex"
    input = "selection"
    pick = "lens:webex-rooms"
    run = "lens:webex-code"

    [[action]]
    id = "scp-down"
    title = "Download file via scp…"
    keywords = ["scp", "fetch"]
    apps = \(terminals)
    pick = "lens:ssh-hosts"
    ask = "Path on the server"
    run = "lens:scp-down"
    output = "show"
    """
}
