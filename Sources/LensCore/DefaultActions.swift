/// The built-in actions: every one is tied to the app in front, or to what is selected / under the mouse there.
/// Copy one into ~/external/lens/settings.toml (same id) to change it, or add `enabled = false`.
public enum DefaultActions {
    static let browsers = #"["com.google.Chrome", "com.microsoft.edgemac", "com.apple.Safari", "com.brave.Browser"]"#
    static let mailApps = #"["com.microsoft.Outlook", "com.apple.mail"]"#
    static let chatApps = #"["Cisco-Systems.Spark", "com.microsoft.teams2", "com.tinyspeck.slackmacgap", "com.apple.MobileSMS"]"#
    public static let writeAppIDs = ["com.microsoft.Outlook", "com.apple.mail", "Cisco-Systems.Spark", "com.microsoft.teams2",
                                     "com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "com.google.Chrome", "com.microsoft.edgemac",
                                     "com.apple.Safari", "com.brave.Browser"]
    static var writeApps: String { "[" + writeAppIDs.map { "\"\($0)\"" }.joined(separator: ", ") + "]" }
    static var chatAndBrowsers: String { String(chatApps.dropLast()) + ", " + String(browsers.dropFirst()) }
    static let terminals = #"["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2"]"#
    static let polish = #"mdgen polish {file} --note 'goes back into an email/message box: body only, no front matter or subject'"#
    static let grammar = #"mdgen polish {file} --note 'fix spelling, grammar and punctuation only; keep the wording, tone and length; body only, no front matter or subject'"#

    public static let toml = """
    # ---- email: Outlook Web / Gmail in a browser, Outlook and Mail on the Mac ----
    [[action]]
    id = "polish-email"
    title = "Polish this email (agent, preview)"
    keywords = ["clean", "rewrite", "outlook"]
    apps = \(browsers)
    url = "outlook\\\\.(live|office|office365|cloud)\\\\.com|mail\\\\.google\\\\.com"
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(polish)"
    output = "replace"
    mine_only = true
    html_run = "mdgen email {file} {base} --no-clipboard"
    ok_exit = [0, 4]

    [[action]]
    id = "polish-email-desktop"
    title = "Polish this email (agent, preview)"
    keywords = ["clean", "rewrite"]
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
    title = "Polish into a new Outlook draft (.eml, your message only)"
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
    title = "Files in a chat… (download, no pop-ups; photos open in the viewer)"
    keywords = ["webex", "attachment", "download", "photo"]
    apps = ["Cisco-Systems.Spark"]
    needs = "webex"
    pick = "lens:webex-rooms"
    pick2 = "lens:webex-files"
    run = "lens:webex-download"

    [[action]]
    id = "webex-attach"
    title = "Attach a recent file to a chat… (you press Enter to send)"
    keywords = ["webex", "attach", "share", "upload", "send"]
    apps = ["Cisco-Systems.Spark"]
    needs = "webex"
    pick = "lens:recent-files"
    pick2 = "lens:webex-rooms"
    run = "lens:webex-attach"

    [[action]]
    id = "webex-polish"
    title = "Polish this message (Webex markdown kept correct, preview)"
    keywords = ["clean", "rewrite", "grammar", "markdown"]
    apps = ["Cisco-Systems.Spark"]
    input = "selection-or-field"
    mine_only = true
    run = "mdgen polish {file} --note 'a Webex chat message, not an email: fix grammar and spelling, keep it short and in my voice; make the markdown render correctly in Webex (lists, **bold**, `code`, ```blocks```, links); no greeting or sign-off added; body only, no front matter or subject'"
    output = "replace"
    ok_exit = [0, 4]

    [[action]]
    id = "webex-connect"
    title = "Connect Webex (once: chats, files and sending without the Webex screens)"
    apps = ["Cisco-Systems.Spark"]
    needs = "!webex"
    run = "lens:webex-connect"

    [[action]]
    id = "fix-grammar-email"
    title = "Fix spelling and grammar now (your message only, Outlook formatting)"
    keywords = ["grammar", "spell", "typo"]
    apps = \(browsers)
    url = "outlook\\\\.(live|office|office365|cloud)\\\\.com|mail\\\\.google\\\\.com"
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(grammar)"
    output = "replace"
    preview = false
    mine_only = true
    html_run = "mdgen email {file} {base} --no-clipboard"
    ok_exit = [0, 4]

    [[action]]
    id = "fix-grammar-email-desktop"
    title = "Fix spelling and grammar now (your message only, Outlook formatting)"
    keywords = ["grammar", "spell", "typo"]
    apps = \(mailApps)
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(grammar)"
    output = "replace"
    preview = false
    mine_only = true
    html_run = "mdgen email {file} {base} --no-clipboard"
    ok_exit = [0, 4]

    [[action]]
    id = "press-download"
    title = "Download this file"
    press = "download|save"
    run = "lens:press"

    # ---- paths (selected, or under the mouse) ----
    [[action]]
    id = "path-open"
    title = "Open {entity}"
    entity = "path"
    run = "open {target}"

    [[action]]
    id = "path-reveal"
    title = "Reveal in Finder: {entity}"
    entity = "path"
    run = "open -R {target}"

    [[action]]
    id = "path-copy"
    title = "Copy path {entity}"
    entity = "path"
    run = "lens:copy"

    [[action]]
    id = "path-webex"
    title = "Attach {entity} to a Webex chat… (you press Enter to send)"
    keywords = ["webex", "attach", "share", "send"]
    entity = "path"
    needs = "webex"
    pick = "lens:webex-rooms"
    run = "lens:webex-attach"

    [[action]]
    id = "path-scp-down"
    title = "Download {entity} from a server (scp)…"
    keywords = ["scp", "ssh", "fetch"]
    entity = "path"
    pick = "lens:ssh-hosts"
    run = "cd ~/Downloads && scp -r {pick}:{entity} . && echo saved to ~/Downloads/$(basename {entity})"
    output = "show"

    [[action]]
    id = "path-scp-up"
    title = "Send {entity} to a server (scp)…"
    keywords = ["scp", "ssh", "upload"]
    entity = "path"
    pick = "lens:ssh-hosts"
    ask = "Folder on the server"
    ask_default = "~"
    run = "scp -r {target} {pick}:{input} && echo sent to {pick}:{input}"
    output = "show"

    [[action]]
    id = "url-open"
    title = "Open {entity}"
    entity = "url"
    run = "open {entity}"

    [[action]]
    id = "url-download"
    title = "Download {entity} to ~/Downloads"
    entity = "url"
    run = "cd ~/Downloads && curl -fsSLOJ {entity} -w 'saved ~/Downloads/%{filename_effective}\\\\n'"
    output = "show"

    [[action]]
    id = "url-copy"
    title = "Copy link {entity}"
    entity = "url"
    run = "lens:copy"

    [[action]]
    id = "jira-open"
    title = "Open Jira {entity}"
    entity = "jira"
    run = "[ -n \\"$LENS_JIRA_URL\\" ] || { echo 'set jira_url in ~/external/lens/settings.toml'; exit 1; }; open \\"$LENS_JIRA_URL/browse/\\"{entity}"

    [[action]]
    id = "jira-copy"
    title = "Copy {entity}"
    entity = "jira"
    run = "lens:copy"

    [[action]]
    id = "email-new"
    title = "New email to {entity}"
    entity = "email"
    run = "open {target}"

    [[action]]
    id = "email-copy"
    title = "Copy address {entity}"
    entity = "email"
    run = "lens:copy"

    # ---- Finder: the selected files ----
    [[action]]
    id = "finder-scp"
    title = "Send selected files to a server (scp)…"
    keywords = ["scp", "ssh", "upload"]
    apps = ["com.apple.finder"]
    input = "files"
    pick = "lens:ssh-hosts"
    ask = "Folder on the server"
    ask_default = "~"
    run = "scp -r {files} {pick}:{input} && echo sent to {pick}:{input}"
    output = "show"

    [[action]]
    id = "finder-webex"
    title = "Attach selected files to a Webex chat… (you press Enter to send)"
    keywords = ["webex", "attach", "share", "send"]
    apps = ["com.apple.finder"]
    needs = "webex"
    input = "files"
    pick = "lens:webex-rooms"
    run = "lens:webex-attach"

    [[action]]
    id = "finder-eml"
    title = "Make an Outlook draft from this markdown (.eml)"
    keywords = ["email", "mdgen", "outlook", "draft"]
    apps = ["com.apple.finder"]
    input = "files"
    run = "for f in {files}; do mdgen email \\"$f\\" \\"${f%.md}\\" --open --no-clipboard && echo \\"draft: ${f%.md}.eml\\"; done; [ -d '/Applications/Microsoft Outlook.app' ] || open -R \\"${f%.md}.eml\\""
    output = "show"

    [[action]]
    id = "ssh"
    title = "SSH to a server…"
    keywords = ["ssh", "connect", "host"]
    apps = \(terminals)
    pick = "lens:ssh-hosts"
    run = "open -na Ghostty --args -e ssh {pick}"

    [[action]]
    id = "scp-down"
    title = "Download a file from a server (scp)…"
    keywords = ["scp", "fetch"]
    apps = \(terminals)
    pick = "lens:ssh-hosts"
    ask = "Path on the server"
    run = "cd ~/Downloads && scp -r {pick}:{input} . && echo saved to ~/Downloads/$(basename {input})"
    output = "show"
    """
}
