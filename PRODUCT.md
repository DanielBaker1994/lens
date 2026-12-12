# Lens: product notes

Raycast is the model. Lens keeps the part that matters for this workflow (a popup that knows where you are and
acts on it) and drops the rest. Everything Lens runs is a shell command or an existing tool (mdgen, herdr,
worktree.sh); Lens itself is only the eyes and the popup.

## Raycast, feature by feature

| Raycast feature | What it is | Lens |
|---|---|---|
| Global hotkey + floating search bar | One key opens a centred palette over any app | **Keep**: hyper+space, non-activating panel |
| Root search over commands | Fuzzy search across every command | **Keep**: subsequence filter over titles + keywords |
| Selected text into commands (`getSelectedText`) | Accessibility first, simulated ⌘C fallback | **Keep**: same strategy, plus web text-marker ranges |
| Frontmost-app awareness | Commands can read the active app / browser tab | **Keep, and go further**: actions match on bundle id + URL regex, ranked first |
| Context under the mouse | (not a Raycast feature) | **Lens-specific**: Accessibility hit-test, OCR fallback, entity detection |
| AI commands on selection | Rewrite / fix grammar with an LLM, paste back | **Keep**: via `mdgen polish` (your herdr email agent), preview then replace |
| Script commands | Shell scripts with a metadata header become commands | **Keep, as config**: `[[action]]` in `~/external/lens.toml` |
| Per-command hotkeys and aliases | A direct key or short alias per command | Later (one hotkey + typing is enough so far) |
| Quicklinks | URL templates with a query (`jira {q}`) | Later: an `input = "query"` action type |
| Extensions store (React/TypeScript API) | Thousands of community extensions | **Cut**: actions are shell commands |
| Clipboard history | Searchable history of copies | **Partly built**: the Recent pill lists files that changed or arrived, and Shots lists screenshots; copied text is not kept (cut) |
| Snippets / text expansion | Typed abbreviations expand anywhere | Cut |
| Window management | Halves, thirds, displays | Cut (AeroSpace) |
| File search | Spotlight-backed file finder | **Cut**: Recent finds what you just touched; Tools ▸ Create File only writes a new file (Bansho no longer has file search) |
| Calculator, conversions, emoji, calendar, notes, focus | Built-in utilities | Cut |
| Cloud sync, teams, accounts, store payments | Product infrastructure | Cut: settings are one file in `~/external` |

## What each app exposes (tested 2026-12-05 on the dev Mac)

| App | App/URL | Field + selection | Under the mouse | Paste back |
|---|---|---|---|---|
| Chrome (any page) | ✓ bundle + page URL | ✓ textarea/contenteditable value; ✓ page selection (text markers) | ✓ AX text of the element; OCR ✓ | ✓ ⌘A/⌘V, clipboard restored |
| Outlook Web (Chrome) | ✓ `outlook.live.com` | ✓ compose body as AXTextArea | n/a | ✓ polished body replaced, paragraphs kept |
| Outlook for Mac (new) | expected ✓ | expected: AX value or ⌘A/⌘C | untested | expected ✓ (no AppleScript in new Outlook) |
| WebEx (`Cisco-Systems.Spark`) | expected ✓ | untested | AX first, OCR fallback (expected to be needed) | expected ✓ |
| Terminals (Ghostty) | ✓ | selection via ⌘C fallback only | OCR | n/a |

Untested rows need the work Mac: run `Lens probe --delay 3` from a terminal, switch to the app, hover the thing,
and read what comes back.

## Next

1. Work Mac: probe WebEx and desktop Outlook; add per-app defaults where Accessibility differs.
2. `input = "query"` (type an argument after picking an action: quicklinks, `jira PAY-1`).
3. Per-action hotkeys (`hotkey = "hyper+p"` on an `[[action]]`) for the one or two used every day.
4. Rich paste: `output = "replace-html"` via `mdgen email` HTML, so Outlook keeps bold/lists.
5. (Done in the Bansho merge) Bansho's file, screenshot and text tools are Lens's own pills now; Bansho keeps only Jira + Confluence.
