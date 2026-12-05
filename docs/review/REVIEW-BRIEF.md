# Peer review brief (product owner)

You are reviewing **Lens** as its product owner, not as an engineer. Do **not** write or change code, and do not
edit any file. Read, think, and report.

## Read

- `docs/review/PRD.md`: what was built, principles, test status, known issues (start here)
- `README.md`: user-facing description
- `Sources/LensCore/DefaultActions.swift`: the actual default action list (titles, which app, inputs)
- Skim as needed: `Sources/Lens/App/LensApp.swift` (popup flow), `Sources/Lens/Core/Executor.swift` (what runs),
  `Sources/Lens/Core/Webex.swift`, `Sources/Lens/Core/ContextCapture.swift`

## Background

The user is a developer at a corporate employer using Outlook, Webex, Chrome, a terminal (Ghostty), Jira/Confluence.
They want to stop switching apps for small jobs: fix an email's grammar quickly and correctly for Outlook, get files
out of Webex without its clunky pop-ups, attach a terminal/Finder file to a Webex chat, find a Chrome tab, move files
to servers. They were very clear: only app-relevant actions, a lean list, never auto-send, edit only their own
message (not quoted thread), never send them into System Settings, transparent logging. They hate generic or
irrelevant options and being asked to do manual steps.

## What I want back

A frank peer review. Lead with what is **bad or risky**; keep praise short.

1. **Top concerns (ranked)**: product, UX, trust/safety, reliability. For each: what, why it matters to this user,
   evidence (file/behaviour), and a concrete recommendation.
2. **Gaps**: features or behaviours a product owner would expect for these jobs that are missing or half-done
   (e.g. failure modes, first-run, work-Mac reality, discoverability, undo).
3. **Principle violations**: anything in the defaults or flows that breaks the principles in the PRD.
4. **Test-status reality check**: which "done" claims you would not accept yet, and what evidence would convince you.
5. **What is good** (brief).
6. **Next 5 things to do**, in order, each one sentence.

Be specific (name actions, files, scenarios). No code. Plain markdown.
