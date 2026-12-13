# Hyper+S audit 03: SSH tab and the non-Outlook/Jira Here tab (2026-12-13)

Driven live in the `lens-test` VM with real keys (`keytap`, `typekeys`) and screenshots, against builds in `~/lens/Lens.app`, real `Rex.app` and the VM's own sshd (`Host selftest`). Out of scope as briefed: Outlook, Jira, Webex. `utm` (192.168.64.1:2222) was **not reachable**, so `[pam]` servers and `ssh-space.sh` were not run; a new case, `ssh-multi.sh`, covers the multi-session Rex paths against `selftest` alone.
URI = `max(0,K-2) + 1.5·M + 2·R + 2·W + 3·F`; K counts the hotkey and each key or click (typed text not counted). Hyper+X = 0.0. Scores are my estimates from what I saw.

## Executive summary

The SSH tab is in good shape: the form, the inline errors, the multi-session Rex handling and both SCP directions worked end to end. **`SSHSpaces.open` was never at risk from a second Rex session** (every call already names `-s SESSION -b BLOCK`): with `decoy-session` open, both `Lens ssh-space selftest 3` run from inside the decoy (`$REX_BLOCK` set) and the palette form made exactly one `selftest` session, three blocks stacked (33 / 33.5 / 33.5 %), `Lens ssh` + Enter in every block, `PANE1` / `PANE2` typed in blocks 1 and 2 of the new session only, Rex selected and in front. Two real defects found and fixed (re-verified live; `make test` 770 tests and VM cases `ssh-multi` `kept-marks` `pills` `keys` `scp-line` green):

1. **Pick files ⌃A marked a folder together with the files inside it, so every file was uploaded twice.** `cd up && ls` shows the folder row and four files; ⌃A marked 5, and `scp -r /tmp/lens-aud-up f-a.txt … selftest:/tmp/dst` left both `dst/f-a.txt` and `dst/lens-aud-up/f-a.txt` on the server. ⌃A now leaves out a folder row when rows inside it are shown too (Space still marks it on purpose; a lone folder is still markable).
2. **A blank Rex session passed for the terminal in front.** With Terminal.app in front and an empty Rex session (`Onboarding`) running beside it, `enrichTerminal` skipped the on-screen check because the block's text was empty and logged `terminal: rex session=Onboarding … paths=3`: that session's paths and cwd/ssh host then fed Terminal.app's context (and the Here/Pick files rows). A block with no text now counts only when the window title names its session (`Rex.isFrontBlock`). Live afterwards: `terminal: rex: none of 6 focused block(s) is the screen in front: ignored`.

The multi-session terminal context itself (our `-s` fix) is right: with Rex.app showing `dirB`, `dirA` or the `selftest` ssh session, the log said `cwd=/private/tmp/dirB`, `cwd=/private/tmp/dirA`, and `cwd=/Users/admin ssh=selftest` respectively; SCP remote → local from the Rex ssh pane opened with server `selftest` already filled.

## URI scoreboard

| Journey | K | M | R | W | F | URI before | URI after |
|---|---|---|---|---|---|---|---|
| Hyper+X region capture (anchor) | 2 | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| SSH to server (neutral app): Hyper+S, ⇧Tab ⇧Tab, `1`, ⏎ on the highlighted server (typed name + Tab + panes + Then run not counted) | 5 | 2 | 1 | 1 | 0 | 10.0 | 10.0 |
| SSH, same, but a stale remembered Then run is prefilled and ⏎ fires it | 5 | 2 | 1 | 1 | 1 | 13.0 | 13.0 (documented) |
| SCP remote → local from a Rex ssh pane (server pre-filled): Hyper+S, ⇧Tab ⇧Tab, `2`, type path, ⏎ | 5 | 2 | 1 | 1 | 0 | 10.0 | 10.0 |
| SCP remote → local, nonexistent remote file (clean failure: red pip + Activity entry, log line) | 5 | 2 | 1 | 1 | 0 | 10.0 | 10.0 |
| SCP local → remote, Terminal after `ls`: Hyper+S, ⇧Tab ⇧Tab, `3`, ⌃A, ⏎, server, Tab, path, ⏎ | 9 | 3 | 2 | 1 | 1 (every file sent twice) | 20.5 | **17.5** (F 0) |
| SCP local → remote from a neutral app (Send empty; files only by typed path) | 7+ | 3 | 2 | 1 | 1 | 18.5 (estimate, not driven live) | same |
| Here (Terminal): Hyper+S, ⇧Tab, ⏎ Mark, ⌃A, ⏎, ⏎ create set → Saved | 6 | 3 | 1 | 1 | 0 | 12.5 | 12.5 |
| Terminal context: Hyper+S with a blank Rex session beside Terminal.app | 1 | 0 | 0 | 0 | 1 (wrong session's paths in the rows) | 3.0 | 0.0 (F 0) |

The "before" for the upload uses F = 1 (silent duplicate upload, no hint on screen).

## Shortcut and interaction consistency

`✓` same as the rest, `–` does nothing / absent, `×` differs.

| Key | Hyper+X | SSH tab | `.sshForm` | `.scpLine` | `.mark` | `.saveTo` | `.fileSet` | Activity |
|---|---|---|---|---|---|---|---|---|
| Esc | cancels | clear filter → close | ✓ drop highlight → clear Server → back to SSH tab (up to 3) | closes the list (typed text back) → back to SSH tab | back (marks kept) | back to marks | back | closes |
| ⏎ | confirm | row (footer `Connect`) | connect (an empty Server box takes the highlighted suggestion) | copy / send | send marked (or this row) | create / add | copy / type paths | – |
| Tab / ⇧Tab | – | next / previous tab | next / previous box | next / previous box | Tab marks (`Space` too) | – | – | – |
| ⌃Y | – | – | – | ghost / list step; **in Send: back to marking** | – | – | – | – |
| ⌃R | – | – | – | swap direction (server and path kept) | – | – | – | – |
| ⌃A | – | – | – | – | every row shown (folder rows with shown files left out) | – | every row | – |
| bare 1–9 / ⌘1–⌘9 | – | run row | – | – | – | – | – | – |
| ⌘/ | – | keys of the step | keys of the step: sheet lists `⌃Y`/`⌃R`/`⌫` (SCP only) under "SSH / SCP boxes", not marked as SCP-only in the form | ✓ | ✓ | ✓ | ✓ | ✓ |
| ⌘Y | – | – | – | – | – | – | – | footer on Here: `⌘Y Activity` |

Footers matched what the keys did on every screen I opened (SSH list, form, SCP line, Pick files, Save to…, Saved).

## What was exercised live

- **SSH tab**: numbered rows `1 SSH to server…`, `2 SCP remote → local`, `3 SCP local → remote` from TextEdit, Terminal and Rex.app; bare `1`/`2` ran the row; `⌘/` sheet listed the right keys.
- **SSH form**: remembered per server (`echo AAA | echo BBB` came back after Tab to the Panes box for `selftest`, `nothing` for an unknown name); `bad host` → "“bad host” is not an ssh name (no spaces, quotes or leading -)", panes `abc` → "Panes: 1–8 (empty = 2)", the form stayed open and nothing was created (checked `rex ls`). Re-running replaced the old `selftest` session each time (`replaced 1 old`). Esc from the form returned to the SSH tab, a second Esc closed the palette.
- **Real Rex multi-session**: CLI from inside a decoy block and the palette with a decoy open, both as above; `echo PANE1 | echo PANE2` typed per pane once `ssh` was foreground and the prompt showed; the decoys got nothing.
- **SCP remote → local**: `selftest:/tmp/lens-audit-remote.txt` → `~/Downloads`: palette closed at once, green pip, file identical, `history.json` records the path; a nonexistent remote file → red pip, `ERROR scp: download failed (exit 1) … No such file or directory`, no hang.
- **SCP local → remote** from Terminal after `ls`: marks, ⌃A, ⏎ → line with `4 files` in Send, ⌃Y in Server opens the server list (documented as `Complete`), upload landed.
- **Here (Terminal)**: `Mark files on screen…` → Save to… (name prefilled from the folder) → Saved (Done / Open here / Upload / Mark more), `sets: added 4 of 4 to lens-aud-up`.
- **VM cases** (all PASS except one): `ssh-multi` (new), `kept-marks`, `pills`, `keys`, `scp-line` (it first failed because my manual `marktest` Terminal window was restored and read as Send; after clearing Terminal's saved state it passes), `filesets` (all but one line, below).

**Not tested live** (read only, or covered by an existing case I did not re-read): `[pam]` servers (utm down), Finder selection → `.scpLine` / `Add selected files to a set…`, a neutral app's empty Send, `⌃N/⌃P` in the Server list, `⌘Z` / `⌫` / `⌘C` / right-click menu in `.fileSet`, Activity panel keys (`j/k`, `c`, `r`), `Lens doctor`, `⌘1–⌘3` with a filter typed on the SSH tab (`pills` covers `⌘1` mid-filter on Tools), missing-file strike-through (the `filesets` case checks the missing file is noticed, skipped in the zip and the drag).
`filesets.sh` still fails "a palette row dragged into Finder (one real file copied)": Lens logs `sets: drag out: 1 file(s) from marktest (palette)` but nothing lands in the drop folder. Neither fix touches drags, but I did not build the previous commit to prove it was failing before.

## Bugs found and fixed

| # | Symptom | Root cause | Fix | Verification |
|---|---|---|---|---|
| 1 | ⌃A in Pick files marked the folder row and its files; every file uploaded twice (`dst/f-a.txt` and `dst/lens-aud-up/f-a.txt`) | `FileMarks.toggleAllShown` took every shown row | folder rows with a shown row inside them are skipped; a lone folder still marks | live: `⌃A: 4 marked, 5 shown` (was 5); `FileSetsTests.selectAllSkipsAFolderWhoseFilesAreShownToo` |
| 2 | Terminal.app in front + blank Rex session: `terminal: rex session=Onboarding … paths=3`, wrong paths in the context | `enrichTerminal` only compared non-empty block text with the screen | `Rex.isFrontBlock`: an empty block counts only when the window title names its session | live log `rex: none of 6 focused block(s) is the screen in front: ignored`; `TerminalSSHTests.aBlankRexBlockIsNotTheTerminalInFront`; `ssh-multi.sh` |
| 3 | no VM check of SSH to server / terminal context with several Rex sessions | `ssh-space.sh` needs the utm VM | new `Tests/vm/cases/ssh-multi.sh` (selftest only, own sessions, kills them) | 11 PASS |

## Remaining high-resistance or awkward paths for humans (ranked)

1. **"SSH to server…" silently closes the running session of that name.** ⏎ on the form with an empty Server box takes the highlighted suggestion (`selftest`) and `rex kill`s the existing `selftest` session, panes and what runs in them. Hitting ⏎ twice from the SSH tab is enough. Proposal: when a session with that label already exists, jump to it (`session.select`) unless ⌘⏎ / a "Replace" verb is chosen, or at least say `replaces the open session` in the footer.
2. **Then run is remembered per server and prefilled** (`echo AAA | echo BBB` came back). A stale command fires on the next ⏎ after login. Proposal: show it dimmed with its age, or only prefill when it was typed in the last day.
3. **SCP local → remote from a neutral app has no way to choose files** except typing paths into Send; ⌃Y goes back to marking only where there is a screen. Proposal: a Choose… button / ⌃O opening an open panel, and Recent Files rows as the source (they already have Upload to Server…).
4. **`cd up && ls` on one line gives only the folder row**; the files appear only when `ls` is its own command. Mark's "N commands" header shows it, but nothing says "files in an `&&` chain are not read". Proposal: split the command line on `&&` / `;` before classifying.
5. **A saved set cannot be found by typing its name in Tools** ("No actions match “lens-aud”"). Sets live in Pick files, the ⚙ menu and the File Sets window; nothing in the footer after Done says where they are. Proposal: list sets as rows (`Open set …`) when the filter matches a set name.
6. **⌃Y means three things** (ghost in Server / Remote path, list step, back to marking in Send) and the only cue is the footer of the box you are in. The key sheet lists it once as `Complete (SCP line)`.
7. **Esc in the SSH form is a three-stage back** (highlight, Server text, step); a user who only wants out types more than once. Proposal: ⌘W is already "close at once"; show it in the form footer.
8. **Failure is only a red pip.** The failed download left a ✕ in the menu bar and a log line; notifications were off in the VM. A person who never glances up never learns the file did not arrive. Proposal: a toast with the first line of scp's stderr, like Copy as Markdown's.
9. **`⌘Y Activity` is in the Here footer only.** From the SSH tab and the SCP line there is no cue; after a transfer the palette is already closed, so the pip is the only way in.
