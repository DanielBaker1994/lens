/// The built-in actions. Copy one into ~/external/lens.toml (same id) to change it, or add `enabled = false`.
public enum DefaultActions {
    public static let toml = #"""
# ---- app-aware ----
[[action]]
id = "polish-email"
title = "Polish email (agent)"
keywords = ["clean", "rewrite", "outlook"]
apps = ["com.google.Chrome", "com.microsoft.edgemac", "com.apple.Safari"]
url = "outlook\\.(live|office|office365|cloud)\\.com|mail\\.google\\.com"
input = "selection-or-field"
run = "mdgen polish {file} --note 'goes back into an email/message box: body only, no front matter or subject'"
output = "replace"
ok_exit = [0, 4]

[[action]]
id = "polish-selection"
title = "Polish selected text (agent)"
keywords = ["clean", "rewrite", "email"]
input = "selection"
run = "mdgen polish {file} --note 'goes back into an email/message box: body only, no front matter or subject'"
output = "replace"
ok_exit = [0, 4]

[[action]]
id = "polish-field"
title = "Polish this text field (agent)"
keywords = ["clean", "rewrite", "message"]
input = "field"
run = "mdgen polish {file} --note 'goes back into an email/message box: body only, no front matter or subject'"
output = "replace"
ok_exit = [0, 4]

[[action]]
id = "polish-email-desktop"
title = "Polish email (agent)"
keywords = ["clean", "rewrite"]
apps = ["com.microsoft.Outlook"]
input = "selection-or-field"
run = "mdgen polish {file} --note 'goes back into an email/message box: body only, no front matter or subject'"
output = "replace"
ok_exit = [0, 4]

# ---- entities (selected, or under the mouse) ----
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
id = "path-nvim"
title = "Open in nvim: {entity}"
entity = "path"
run = "open -na Ghostty --args -e nvim {target}"

[[action]]
id = "path-quicklook"
title = "Quick Look {entity}"
entity = "path"
run = "qlmanage -p {target} >/dev/null 2>&1"

[[action]]
id = "url-open"
title = "Open {entity}"
entity = "url"
run = "open {entity}"

[[action]]
id = "url-copy"
title = "Copy link {entity}"
entity = "url"
run = "lens:copy"

[[action]]
id = "url-download"
title = "Download {entity} to ~/Downloads"
entity = "url"
run = "cd ~/Downloads && curl -fsSLOJ {entity} -w 'saved %{filename_effective}\\n'"
output = "show"

[[action]]
id = "jira-open"
title = "Open Jira {entity}"
entity = "jira"
run = "[ -n \"$LENS_JIRA_URL\" ] || { echo 'set jira_url in ~/external/lens.toml'; exit 1; }; open \"$LENS_JIRA_URL/browse/\"{entity}"

[[action]]
id = "jira-copy"
title = "Copy {entity}"
entity = "jira"
run = "lens:copy"

[[action]]
id = "email-copy"
title = "Copy address {entity}"
entity = "email"
run = "lens:copy"

# ---- anywhere ----
[[action]]
id = "inspect"
title = "Inspect context (what Lens can see here)"
keywords = ["debug", "probe"]
run = "lens:inspect"
output = "show"

[[action]]
id = "dotfiles-check"
title = "Dotfiles: setup.sh check"
run = "~/.dotfiles/setup.sh check"
output = "show"

[[action]]
id = "refresh-aerospace"
title = "Refresh AeroSpace"
run = "pkill -x AeroSpace; sleep 1; open -a AeroSpace"

[[action]]
id = "edit-config"
title = "Lens: edit ~/external/lens.toml"
keywords = ["settings", "config", "actions"]
run = "lens:edit-config"

[[action]]
id = "permissions"
title = "Lens: permissions (Accessibility, Screen Recording)"
run = "lens:permissions"
"""#
}
