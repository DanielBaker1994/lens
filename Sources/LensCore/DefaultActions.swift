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

    # ---- chat: Webex, Teams, Slack, Messages ----
    [[action]]
    id = "polish-message"
    title = "Polish this message (agent, preview)"
    keywords = ["clean", "rewrite", "webex"]
    apps = \(chatApps)
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(polish)"
    output = "replace"
    ok_exit = [0, 4]

    [[action]]
    id = "copy-message"
    title = "Copy the message under the mouse"
    apps = \(chatApps)
    input = "under-mouse"
    run = "lens:copy"

    # ---- writing: mail, chat, browser fields ----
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
    id = "fix-grammar"
    title = "Fix spelling and grammar now (no preview)"
    keywords = ["grammar", "spell", "typo"]
    apps = \(chatApps)
    input = "selection-or-field"
    role = "AXTextArea"
    run = "\(grammar)"
    output = "replace"
    preview = false
    ok_exit = [0, 4]

    [[action]]
    id = "polish-selection"
    title = "Polish the selected text (agent, preview)"
    keywords = ["clean", "rewrite"]
    input = "selection"
    run = "\(polish)"
    output = "replace"
    ok_exit = [0, 4]

    # ---- a file card / attachment under the mouse (Webex, Outlook, Teams…): press its own Download button ----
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
    id = "path-nvim"
    title = "Open in nvim: {entity}"
    entity = "path"
    run = "open -na Ghostty --args -e nvim {target}"

    [[action]]
    id = "path-quicklook"
    title = "Quick Look {entity}"
    entity = "path"
    run = "qlmanage -p {target} >/dev/null 2>&1"

    # ---- links, tickets, addresses ----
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
    id = "jira-worktree"
    title = "Worktree for {entity}"
    entity = "jira"
    run = "~/.dotfiles/bash/worktree.sh {entity}"
    output = "show"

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
    id = "finder-copy-paths"
    title = "Copy paths of selected files"
    apps = ["com.apple.finder"]
    input = "files"
    run = "lens:copy"

    [[action]]
    id = "finder-nvim"
    title = "Open selected files in nvim"
    apps = ["com.apple.finder"]
    input = "files"
    run = "open -na Ghostty --args -e nvim {files}"

    # ---- terminals ----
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
