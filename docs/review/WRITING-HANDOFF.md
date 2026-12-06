# Writing Features — Hand-off (2026-12-05)

## 1. What changed

Implemented the three writing features per `docs/review/WRITING-BRIEF.md`:

1. **Rewrite as… (`rewrite-email`, `rewrite-email-desktop`, `webex-rewrite`)** — Same gating as the polish rows (`browsers` + webmail URL + `AXTextArea` for `rewrite-email`; `com.microsoft.Outlook` / `com.apple.mail` + `AXTextArea` for `rewrite-email-desktop`; `Cisco-Systems.Spark` for `webex-rewrite`). Opens an `ask` step directly without requiring a `pick` step (`"How should it change?"`, placeholder `"shorter, more direct, decline politely, push back on the date"`), runs `mdgen polish {file} --note 'rewrite: '{input}'; …body only'` with safe shell quoting, and shows the diff preview where `⏎` replaces. Email rows enforce `mine_only = true` (quoted thread untouched) and generate Outlook HTML via `mdgen email`; `webex-rewrite` keeps Webex Markdown valid without email reply splitting.
2. **Paste Markdown as Outlook formatting (`paste-md-outlook`, `paste-md-outlook-desktop`)** — Gated to Outlook Web (`outlookWebURLPattern` in browsers), Outlook desktop, and Apple Mail while typing in an editable compose body (`AXTextArea`), and offered **only** when the clipboard holds Markdown detected by `MarkdownDetect.isMarkdown(_:)` (ATX headings, `**bold**`, lists, `[text](https://…|mailto:…)` links, and paired backtick/tilde code fences). Runs `mdgen email` on the clipboard text via built-in `lens:paste-md-outlook` (no agent, no `herdr` dependency, no preview), verifies focus/role/field snapshot via `Executor.prePasteCheck`, and pastes the HTML at the cursor via `TextIO.paste(..., selectAll: false, html: html)` (no `⌘A`, no selection restore), restoring the original clipboard afterwards.
3. **Your own prompts (`prompt = "..."` in `[[action]]`)** — User actions in `~/external/lens/settings.toml` may specify `prompt` instead of `run`. `ActionConfig.decode` expands `prompt` via `PromptAction.expand` into the same `mdgen polish` replace flow with diff preview (`input = "selection-or-field"`, `output = "replace"`, `ok_exit = [0, 4]`), automatically enabling `mine_only = true`, `role = "AXTextArea"`, and Outlook HTML when `apps`/`url` target email apps/webmail (and Webex Markdown guidance when targeting Webex), while respecting explicit TOML overrides and gating strictly by the action's own `apps`/`url`. No default rows added; documented with one example in `README.md` and `Config.template`.

All changes remain uncommitted on `main` (per brief constraints: no commit, no push/release, no live desktop driving, nothing outside `~/src/lens` touched).

### File summary

| File | Changes |
|---|---|
| `Sources/LensCore/TextUtils.swift` | Added `MarkdownDetect.isMarkdown(_:)` (headings, `**bold**`, multi-item bullet/ordered lists + task lists, inline http/mailto links, paired code fences) and `PromptAction` (`targetsEmail`, `targetsWebex`, `polishCommand`, `expand`). |
| `Sources/LensCore/Context.swift` | Added `AppContext.clipboardHasMarkdown`. |
| `Sources/LensCore/Actions.swift` | Added `Action.prompt`, `Action.askPlaceholder`, `Action.clipboardMarkdown`; updated `ActionConfig.decode` to expand `prompt` (validating mutually exclusive `run`/`prompt` and non-empty `prompt`) and decode `ask_placeholder`/`clipboard_markdown`; updated `ActionMatcher.items` to gate on `clipboardMarkdown` and enforce `role` + editability on `.clipboard` actions that specify `role`. |
| `Sources/LensCore/DefaultActions.swift` | Added `emailHTMLRun`, `outlookWebURLTOML`, `rewriteEmail`, `rewriteWebex`, `rewritePlaceholder`, and default rows `rewrite-email`, `rewrite-email-desktop`, `webex-rewrite`, `paste-md-outlook`, `paste-md-outlook-desktop`. |
| `Sources/Lens/Core/ContextCapture.swift` | Populated `ctx.clipboardHasMarkdown` from `NSPasteboard.general` using `MarkdownDetect.isMarkdown`. |
| `Sources/Lens/Core/Executor.swift` | Added `Replace.insertAtCursor`, required non-empty `ask` input when `askDefault` is empty, removed stale `.email.html` before running `mdgen email` in `outlookHTML`, passed `fieldSnapshot` into `builtin`, and implemented `lens:paste-md-outlook`. |
| `Sources/Lens/App/LensApp.swift` | Updated `run(_:)` to open `.ask` directly when `pick == nil`, ignored empty Enter in `.ask` when `askDefault` is empty, skipped selection restore in `accept()` when `insertAtCursor` is true, and added optional `--input` support to `devRun`. |
| `Sources/Lens/UI/Palette.swift` | Used `item.action.askPlaceholder ?? prompt` for `.ask` field placeholder and `doc.on.clipboard` icon for `lens:paste-md-outlook`. |
| `Sources/Lens/main.swift` | Printed `clipboard=markdown` in `Lens probe` and forwarded optional `--input` in `Lens dev-run`. |
| `Sources/Lens/Support/Config.swift` | Added one `prompt = "turn this into a status update"` example to the settings template. |
| `README.md`, `docs/ACTIONS.md` | Added the new Outlook/Webex rows and documented `prompt`, `ask_placeholder`, and one custom-prompt example. |
| `Tests/LensCoreTests/LensCoreTests.swift` | Updated existing default/matcher assertions and added `MarkdownDetectTests`, `PromptActionTests`, `rewriteGatedLikePolish`, and `pasteMarkdownOutlookGatedToOutlookComposeAndMarkdownClipboard`. |

### Key decisions

1. **Safe shell quoting for `{input}` inside `--note`:** `Template.expand` single-quotes `{input}`, so placing `{input}` inside `'rewrite: {input}; …'` would have closed the outer single quote and left user input unquoted in bash. Closing and reopening the single-quoted literal (`'rewrite: '{input}'; …'`) keeps bash concatenation as one argument with zero shell injection or word splitting. `PromptAction.polishCommand` uses the same split-and-quote pattern if a user's `prompt` contains `{input}`.
2. **List detection threshold in `MarkdownDetect`:** Single `- ` lines are common in plain-text signatures (`"- Daniel"`) and single `1. ` lines appear in prose, so bullet/ordered lists require ≥2 matching lines (while `- [ ]` / `- [x]` task items match on 1 line). Links require `http://`, `https://`, or `mailto:` to avoid false positives on code like `arr[0](x)`. Code fences require a matching closing fence line.
3. **At-cursor paste via `Executor.Replace.insertAtCursor`:** Routing `lens:paste-md-outlook` through `Executor.Replace(selectAll: false, insertAtCursor: true)` with `preview = false` reuses `LensApp.accept()`, `Executor.prePasteCheck`, and `TextIO.paste` (clipboard save → `.html` + `.string` → `⌘V` → clipboard restore) without clobbering the Undo snapshot (`original == ""`) or attempting selection restoration.
4. **Outlook Web vs Gmail for `paste-md-outlook`:** Gated to `outlookWebURLPattern` (not `mail.google.com`) to match the brief ("typing in Outlook Web / Outlook desktop / Mail").

---

## 2. Test & build results

- **`make test`:**
  ```text
  Build complete! (28.49 secs.)
  ✔ Test run with 72 tests in 15 suites passed after 0.022 seconds.
  ```
- **`make app`:**
  ```text
  Build complete! (40.16 secs.)
  /Users/danielbaker/Library/Caches/LensBuild/Lens.app: replacing existing signature
  built /Users/danielbaker/Library/Caches/LensBuild/Lens.app  [signed: kitchen-sink codesign]
  ```
- Zero Swift compiler warnings in both debug and release builds.

---

## 3. What to test live

1. **Rewrite as… (`rewrite-email`, `rewrite-email-desktop`, `webex-rewrite`):**
   - In Outlook Web (`Tests/fixtures/outlook-web-compose.html#reply` or real Outlook Web): focus the compose body, press `hyper+space`, select **Rewrite as…**. Verify the `ask` step appears directly with `"How should it change?"` and placeholder `"shorter, more direct, decline politely, push back on the date"`.
   - Test pressing `⏎` with empty input (stays on the `ask` prompt) and `esc` (returns to the action list).
   - Type an instruction containing quotes/punctuation (e.g. `don't agree, push back on Friday`), press `⏎`, verify the diff preview appears with the quoted thread note (`Only your message changes…`), press `⏎`, and confirm only the user's part is replaced with Outlook HTML while the quoted thread is untouched.
   - Repeat via `LENS_DEV=1`: `Lens dev-run rewrite-email --input "shorter" --accept`.
   - In Webex: focus a message box, trigger **Rewrite as…**, verify Webex Markdown is preserved and no greeting/sign-off is added.
2. **Paste Markdown as Outlook formatting (`paste-md-outlook`, `paste-md-outlook-desktop`):**
   - Copy plain text (e.g. `"hello world"`) → open Lens in Outlook Web compose body → verify **Paste Markdown as Outlook formatting** is **not** shown.
   - Copy Markdown (e.g. `"## Update\n\n- **Done**: shipped\n- See [notes](https://example.com)"`) → place cursor mid-message in Outlook Web compose body (existing text above/below) → trigger **Paste Markdown as Outlook formatting**.
   - Verify no preview is shown, formatted HTML pastes at the cursor without replacing surrounding text (no `⌘A`), and `pbpaste` afterwards still returns the original Markdown clipboard text.
   - Confirm the row is hidden in Outlook Web subject/search box, Gmail, and non-Outlook tabs.
3. **Your own prompts (`prompt = "..."`):**
   - Create a temporary `LENS_CONFIG=/tmp/lens-prompt-test.toml` with the `status-update` example from `README.md` (using `apps = ["com.google.Chrome"]` and `url = "localhost:8731"` or `outlook\\.cloud\\.microsoft`).
   - Run `LENS_CONFIG=/tmp/lens-prompt-test.toml Lens items` over Outlook Web compose vs a non-matching tab to confirm gating, then run the row in `Lens.app` (`LENS_DEV=1`) to confirm diff preview, `mine_only` protection, and Outlook HTML paste.

## 4. Risks / notes

- **Non-Outlook `prompt` URLs in tests:** `PromptAction.targetsEmail` recognizes real Outlook/Gmail URL regexes (not `localhost`), so a local fixture test using `url = "localhost:8731"` needs explicit `mine_only = true` if testing email-specific behavior against `localhost`.
- **Single-item Markdown bullets:** A single-line `- item` without bold/headings/links/checkbox is intentionally treated as plain text to avoid false positives on `- Name` signatures.
