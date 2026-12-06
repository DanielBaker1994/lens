# Brief: three writing features (Claude's decision, 2026-12-05)

1. **Rewrite as…** (`rewrite-email`, `rewrite-email-desktop`, `webex-rewrite`): same gating as the polish rows. An
   `ask` step ("How should it change?", examples in the placeholder: shorter, more direct, decline politely, push back
   on the date) → `mdgen polish {file} --note 'rewrite: {input}; …body only'` → preview with diff, ⏎ replaces. Email
   rows use mine_only (never the quoted thread) and Outlook HTML like polish; Webex keeps Webex markdown.
2. **Paste Markdown as Outlook formatting** (`paste-md-outlook`, `paste-md-outlook-desktop`): typing in Outlook Web /
   Outlook desktop / Mail, clipboard holds Markdown (detect: headings, **bold**, lists, links, code fences; offer the
   row only then). Runs `mdgen email` on the clipboard text and pastes the HTML at the cursor (no select-all, no
   agent); clipboard restored afterwards. No preview.
3. **Your own prompts**: an `[[action]]` in settings may give `prompt = "turn this into a status update"` instead of
   `run`; Lens turns it into the same mdgen polish replace flow as Rewrite (preview, mine_only for email apps), gated
   by the action's own `apps`/`url`. No default rows. Document with one example in README and the settings template.

Rules: docs/ACTIONS.md conventions (add the rows), short titles, unit tests (Markdown detection, prompt → run
expansion, gating), reuse Executor/TextIO, one-line comments. Same hard constraints as IMPLEMENT-BRIEF.md.
`make test` + `make app` green; you cannot commit. Finish with docs/review/WRITING-HANDOFF.md.
