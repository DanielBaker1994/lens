# "Draft reply from my notes" Hand-off (2026-12-05)

## 1. What changed

Implemented the `draft-reply` (Outlook Web / Gmail) and `draft-reply-desktop` (Outlook desktop / Apple Mail) rows per `docs/review/DRAFT-REPLY-BRIEF.md` and `docs/ACTIONS.md`. All edits remain uncommitted in the working tree on `main` (per brief constraints: no commit, no push, no live desktop interaction, nothing outside `~/src/lens` touched).

### Summary of file changes

| File | Changes |
|---|---|
| `Sources/LensCore/Context.swift` | Added `AppContext.hasQuotedThread` (Bool, default `false`), `EmailSplit.hasQuotedThread(_:)` (`!split(body).rest.isEmpty`), and `ReplyPrompt` (`format(notes:thread:)` writing `# MY NOTES` + `---` + `# THREAD (context, do not rewrite)`, plus defensive `cleanOutput(_:)` to strip any leaked prompt headings/thread section if the agent leaves them in the file). |
| `Sources/LensCore/Actions.swift` | Added `Action.replyContext` (TOML key `reply_context = true`) and gated matching in `ActionMatcher.items` with `if a.replyContext && !ctx.hasQuotedThread { continue }`. |
| `Sources/LensCore/DefaultActions.swift` | Added `draftReply` command (`mdgen polish {file} --note '...'` describing the `# MY NOTES` and `# THREAD (context, do not rewrite)` sections and requiring reply body only) and default rows `draft-reply` (`apps = browsers`, `url = webmailURLTOML`, `input = "field"`, `role = "AXTextArea"`, `output = "replace"`, `mine_only = true`, `reply_context = true`, `html_run = "mdgen email {file} {base} --no-clipboard"`, `ok_exit = [0, 4]`) and `draft-reply-desktop` (same with `apps = mailApps`). |
| `Sources/Lens/Core/ContextCapture.swift` | Populated `ctx.hasQuotedThread = EmailSplit.hasQuotedThread(v)` whenever the focused editable field exposes `AXValue`. |
| `Sources/Lens/Core/Executor.swift` | Extended the `EmailSplit` block for `a.replyContext`: requires a clean quoted thread (`untouched > 0`) and non-empty notes above it, sets `mineRange = NSRange(location: 0, length: parts.mineLength)` and `selectAll = false` (identical range-only replacement safety as polish), writes `ReplyPrompt.format(notes: parts.mine, thread: parts.rest)` into `{file}`, guards against unmodified prompt files (`produced == fileInput`, e.g. exit 4) so headings/thread are never pasted back, strips any added YAML front matter, runs `ReplyPrompt.cleanOutput`, rejects empty replies, and passes `original: parts.mine` so the diff preview and Undo recovery compare against the user's rough notes while `mdgen email` renders Outlook HTML. |
| `Sources/Lens/main.swift` | Updated `Lens probe` text output to append `reply` on the `focused` line when `ctx.hasQuotedThread` is true (`Lens probe --json` also includes `hasQuotedThread`). |
| `Tests/LensCoreTests/LensCoreTests.swift` | Added `draft-reply` / `draft-reply-desktop` checks in `defaultTitlesAreShortAndClean` and `rejectedRowsStayOut`, `MatcherTests.draftReplyOfferedOnlyOnReplies` (covering `#reply` vs `#new` bodies, all 6 webmail URLs, Outlook desktop + Apple Mail, `AXTextField` subject/search exclusion, non-webmail exclusion, and uncertain splits), and `ReplyPromptTests` (section layout/order, frontmatter non-interference, passthrough on clean replies, and stripping leaked headings/thread). |
| `docs/ACTIONS.md`, `README.md` | Marked "Draft reply from my notes" as `have` in `docs/ACTIONS.md` and documented it in `README.md`. |

### Key design decisions

1. **Temp-file layout (`mdgen polish` interface):** Checked `mdgen polish --help` and `~/.dotfiles/markdown_generator/mdgen.py` — `mdgen polish` only accepts `src`, `--lines`, and `--note` (no separate context argument). `ReplyPrompt.format` writes `# MY NOTES`, a `---` divider, and `# THREAD (context, do not rewrite)` into `~/Library/Caches/lens/draft-reply.md` (distinct filename from `polish-email.md`, so `mdgen` automatically `/clear`s the agent between rows), and `--note` explicitly instructs the agent to replace the entire file with only the reply body.
2. **`input = "field"` (instead of `selection-or-field`):** Drafting a reply always needs both the user's rough notes and the quoted thread below them, and always replaces `0..<mineLength` (only the notes). Using `input = "field"` ensures the full field is read even if a word happens to be highlighted, and ensures `role = "AXTextArea"` is always enforced.
3. **Output safety:** Checking `produced == fileInput` before diffing handles `mdgen polish` exit code 4 (file untouched) without ever showing or pasting the prompt template. `ReplyPrompt.cleanOutput` additionally rescues the reply if the agent edits in place and forgets to delete `# MY NOTES` or `# THREAD (context, do not rewrite)`.

### Code-path check against `Tests/fixtures/outlook-web-compose.html`

- **Reply variant (`#reply`, `#editor-reply`):** `div[contenteditable="true"][role="textbox"][aria-multiline="true"]` maps to `AXTextArea` (`editable = true`). `#divRplyFwdMsg` exposes `From: Sarah Chen <sarah.chen@contoso.com>\nSent: Thursday, December 3, 2026 4:18 PM\n...`, which `EmailSplit.split` splits cleanly right before `From:`. `ctx.hasQuotedThread` is `true`, `draft-reply` is offered (`["polish-email", "fix-grammar-email", "draft-reply", "chrome-tabs"]`), `ReplyPrompt.format` sends notes + quoted thread, preview diffs against notes, and `⏎` selects only `0..<parts.mineLength` via `ContextCapture.select` + pastes `mdgen email` HTML, leaving `<hr>`, `#divRplyFwdMsg`, and `.BodyFragment` untouched.
- **New message variant (`#new`, `#editor-new`):** No reply header in `AXValue` → `EmailSplit.hasQuotedThread` is `false` → `ctx.hasQuotedThread` is `false` → `draft-reply` is hidden (`["polish-email", "fix-grammar-email", "chrome-tabs"]`).

---

## 2. Test & build results

Verified inside the sandbox using `DEVELOPER_DIR=/Library/Developer/CommandLineTools`, `CLANG_MODULE_CACHE_PATH=/tmp/clang-cache`, `--disable-sandbox`, `--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`, and `/tmp/LensBuild` (matching `Makefile` without touching the live desktop or opening the bundle):

- **Unit tests (`swift test`):**
  ```text
  Build complete! (6.06 secs.)
  ✔ Test run with 52 tests in 10 suites passed after 0.011 seconds.
  ```
- **Release build + `.app` bundle assembly (`swift build -c release` + `Makefile` `app:` steps):**
  ```text
  Build complete! (13.45 secs.)
  built /tmp/LensBuild/Lens.app  [signed: -]
  ```
- **Zero Swift compiler warnings** in both debug and release builds.

> Outside the sandbox, run `make test && make app` to verify with the real code-signing identity and default `~/Library/Caches/LensBuild` stage before committing.

---

## 3. What Claude should test live

1. **Fixture gating (`Tests/fixtures/outlook-web-compose.html`):**
   - Serve `python3 -m http.server 8731 -d Tests/fixtures` and open both `#reply` and `#new` in Chrome (using a temp `LENS_CONFIG` overriding `draft-reply`'s `url` to `localhost:8731`, or testing on live Outlook Web `outlook.cloud.microsoft` / `outlook.live.com`).
   - Focus `#editor-reply`: run `Lens probe` (confirm `focused AXTextArea editable=true ... reply`) and `Lens items` (confirm `draft-reply` appears).
   - Switch to `#new` and focus `#editor-new`: run `Lens probe` (confirm no `reply`) and `Lens items` (confirm `draft-reply` is hidden).
   - Focus the subject `<input>` (`Add a subject`) on `#reply`: confirm `draft-reply` is hidden.
2. **End-to-end reply drafting + range-only replacement:**
   - On `#reply` (or a real Outlook Web draft reply), replace the top lines above `<hr>` with rough notes such as `"yes friday, ask for budget, cc Sam"`.
   - Trigger **Draft reply from my notes** via `hyper+space` (or `Lens dev-run draft-reply`).
   - Confirm the preview opens with Diff vs the rough notes (not vs the prompt file), note mentions `"Only your message changes; the quoted thread below it (… chars) is left untouched."` and `"Outlook HTML ready (mdgen email)."`, and the drafted reply uses names/facts from the thread (e.g., Sarah, December 18 / Friday) with no `# MY NOTES` / `# THREAD` headings or front matter.
   - Press `⏎` to replace: verify **only** the notes are replaced with formatted Outlook HTML and the `<hr>` + `From: Sarah Chen...` quoted thread below is completely intact.
   - Check the menu bar item **"Copy last pre-edit text (Undo)"** copies the original rough notes (not the `# MY NOTES`/`# THREAD` file).
3. **Edge cases:**
   - Delete all text above the quoted thread on a reply and run `draft-reply`: confirm Lens shows `"Nothing found above the quoted reply thread — type rough notes at the top first."` without calling the agent.
   - Press `Esc` mid-run: confirm the `mdgen`/`herdr` child process group is terminated cleanly and Outlook's compose pane stays open.
   - Test on Outlook desktop and/or Apple Mail when available (confirm `draft-reply-desktop` offers on reply, hides on new compose, and preserves the quoted thread on replace).
