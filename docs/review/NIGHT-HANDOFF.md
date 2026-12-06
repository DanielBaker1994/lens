# Hand-off: overnight Workflow Friction Audit of Lens (2026-12-05)

Work all night on the audit at the end of this file. You start with no context: read first, then inspect code, then
verify on the live app. The user is asleep: never ask questions, decide and keep going, and leave the result in
`docs/review/FRICTION-AUDIT.md` (commit it; docs only, no code changes).

## Read first (in this order)

1. `~/src/lens/docs/FEATURES.md`: every feature and flow as built (the doc for this audit).
2. `~/src/lens/docs/ACTIONS.md` (row spec + what was rejected), `~/src/lens/CLAUDE.md` (incl. "Live testing"),
   `~/.dotfiles/CONVENTIONS.md`.
3. `~/src/lens/docs/review/`: `PRD.md`, `REVIEW.md` (first product review), `CODE-REVIEW.md` (19 code findings),
   `*-HANDOFF.md` (what each build round did), `*-BRIEF.md`.
4. Code: `Sources/LensCore/DefaultActions.swift` (all rows), `Sources/LensCore/Actions.swift` (matching),
   `Sources/LensCore/Context.swift` (EmailSplit), `Sources/Lens/App/LensApp.swift` (popup, accept/paste, dev hooks),
   `Sources/Lens/Core/Executor.swift`, `ContextCapture.swift` (incl. web text-marker selection), `TextIO.swift`,
   `Webex.swift`, `Outlook.swift`, `Sources/Lens/UI/AppButton.swift` + `GrammarBadge.swift` (Lens button / badge).

## State

- Repo `~/src/lens`, branch `main`, everything committed locally, **not pushed or released** (latest: `76f4b38`).
  `/Applications/Lens.app` is the old 1.0.7; the current build runs from `~/Library/Caches/LensBuild/Lens.app`
  (`make app`, `make test`: 73 tests pass).
- Artifacts the user has seen: "Lens in action" (real screenshots, https://claude.ai/artifact/MbRvRJ5daj8K28MhGfS9oE)
  and "Lens flows" (per-flow verdicts, https://claude.ai/artifact/K7wQHfasUrXEadSDJ4ggMa).
- Not testable here: signed-in Outlook Web (session expired; never enter passwords), Outlook desktop (not signed in),
  Webex (app signed out; use the mock API), the work Mac.

## What the user wants (hard rules, from this session)

- A few jobs done extremely well in Outlook (web + desktop), Webex, Ghostty, Finder: fix/rewrite email text in place,
  Outlook drafts, Webex files in/out, attach files, move files to servers. Lean list, app-aware only.
- Rejected as useless (do not recommend again): copy link/address/key/path, open link/path, new email, SSH row,
  any summary (thread, ticket, page, chat catch-up), explain error, Chrome tab switcher, Apple Mail. A row must beat a
  native gesture (right-click, ⌘C, ⌘⇧A, typing `ssh host`).
- Never send anything on the user's behalf; never touch the quoted email thread; never send the user to System
  Settings; log everything. Short, plain reporting; approvals as one checkbox prompt; no walls of output.

## Live-testing toolkit (how to drive the real app without a human)

```bash
cd ~/src/lens && . Tests/live/cap.sh && build && serve && relaunch   # helpers, Outlook Web copy on :8733, Lens with LENS_DEV=1
nav reply; focusbody; $L dev-run fix-grammar-email; waitlog "html exit"; shot preview; $L dev-accept; waitlog "paste: done"
python3 Tests/live/webexmock/mock.py &                                # mock Webex API (127.0.0.1:8732, token test-token)
ssh utm-ubuntu true                                                   # UTM test VM for scp (utmctl start ubuntu-usb)
```

- **macOS screen-capture dialog** ("Lens is requesting to bypass the system private window picker…", Allow / Open
  System Settings): the user approved clicking Allow. Synthetic mouse clicks are ignored on it; press it via
  Accessibility (`dlg` in cap.sh does this):
  `osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow" of window 1'`
- **Chrome blocked / cluttered / stuck bubble** ("Move your tabs to the side" swallows clicks, AppleScript says
  "Can't get window 1"): the user authorized killing it: `pkill -9 -x "Google Chrome"`, then reopen the page as an app
  window (no tab strip): `open -na "Google Chrome" --args --app="http://127.0.0.1:8733/outlook-web-compose.html?u=outlook.office.com#reply"`.
- **Clicking buttons** (Lens button, popup rows): use `$BIN/click X Y` (real click with click count). Plain CGEvent
  down/up (`mouse.swift`) is ignored by AppKit buttons. Find floating windows and their frames with `$BIN/wins`.
- **Focusing the message body** when clicks are swallowed: `$BIN/axfocus <Chrome pid> "Message body"`.
- **Typing / pressing keys**: keystrokes posted from a terminal process are dropped by macOS, so `Lens run --apply`
  never really pastes. Drive the app itself: `Lens dev-run ID [--input TEXT] [--accept]`, `Lens dev-choose TEXT`
  (pick an option / answer an ask step), `Lens dev-accept` (press Replace on the preview).
- **Outlook Web copy** (`Tests/fixtures/outlook-web-compose.html`): `#reply` (typos + quoted thread), `#new` (fresh
  message), `#notes` (rough notes above the thread). The `?u=outlook.office.com` query makes the real Outlook rows
  match on localhost.
- **Restarting Lens**: `pkill -x Lens` (never `pkill -f …Lens.app…`: it matches and kills your own shell).
  Relaunch with your real settings afterwards: `open ~/Library/Caches/LensBuild/Lens.app`.
- **Second opinion**: Antigravity CLI, read-only: `agy -p "…" --model gemini-4-neon-high --effort high --mode plan
  --print-timeout 0 > out.md`. It cannot commit; check its claims against the code before using them.
- Do not drive the user's real accounts, send messages, or press anything you have not identified. Inspect UI;
  never bulk-press elements.

## The task (verbatim from the user)

Workflow Friction Audit — Challenge Your Own Implementation

You are reviewing an application whose primary purpose is to eliminate friction from everyday computer workflows.

This is not intended to be another AI chatbot, productivity dashboard, or application launcher. It is a
context-aware workflow enhancement layer that understands what application the user is working in and provides
functionality that makes completing tasks faster, easier, and more seamless.

The central product philosophy is:

Reduce the number of actions, context switches, interruptions, and cognitive decisions required to accomplish
something on a computer.

Examples of the intended experience:

* Email: Detect when the user is composing an email and provide contextual grammar improvements, rewriting, and
  polishing directly within the email workflow. No copying, switching applications, or manually prompting an AI.
* Terminal: Understand that the user is working in a terminal and provide context-aware operations such as quickly
  initiating SCP transfers, understanding commands, or acting on relevant terminal context.
* Webex: Make sharing attachments, files, and relevant information substantially faster by understanding the
  current application and available context.
* General computer usage: Identify opportunities to assist with whatever the user is currently doing without
  requiring them to explicitly open an assistant or explain their context.

Your task is to interrogate the work you have just completed.

Do not assume your implementation is good simply because it works. Do not defend decisions just because you made
them. Your responsibility is to find weaknesses, unnecessary complexity, missed opportunities, and decisions that
undermine the product philosophy.

1. Challenge your implementation decisions

For every significant change you made, explain:

* What problem were you actually solving?
* What friction does this remove?
* How many user actions or context switches does it eliminate?
* Why did you choose this implementation?
* What alternatives did you consider?
* What assumptions did you make about how the user works?
* Are those assumptions justified?
* Does the implementation introduce any new friction?
* Is this the simplest possible solution?

Explicitly identify decisions that were made out of convenience rather than because they represent the best user
experience.

2. Evaluate the actual user experience

Think about the experience from the user's perspective, not the developer's perspective.

Challenge the following:

* Does the user have to invoke the assistant when it could proactively understand the context?
* Are there unnecessary clicks, keyboard shortcuts, dialogs, confirmations, or menus?
* Does the user have to provide information the application could already infer?
* Are there unnecessary transitions between applications?
* Does the interface interrupt the user at the wrong time?
* Does the application require too much configuration?
* Does the user need to remember how to use features?
* Are there situations where doing nothing is actually better than displaying assistance?

Pay particular attention to the difference between an application being context-aware and actually being
context-useful.

Knowing that the user is in an email client is not enough. The application should understand what the user is
trying to accomplish and provide assistance that meaningfully reduces effort.

3. Challenge the architecture

Review the technical implementation and identify:

* Unnecessary abstractions and complexity.
* Tightly coupled application-specific functionality.
* Opportunities for reusable contextual capabilities.
* Fragile assumptions about application state.
* Performance overhead from monitoring active applications.
* Unnecessary background processes.
* Reliability issues and failure modes.
* Security and privacy implications of reading application context.
* Whether functionality is being implemented in the correct layer.

Consider whether new integrations should be built as reusable capabilities rather than isolated features.

For example, email polishing, terminal assistance, and attachment sharing are different workflows, but they may
share common infrastructure for detecting context, understanding intent, presenting assistance, and executing
actions.

Do not introduce abstractions simply for architectural elegance. They must make the product easier to extend,
maintain, or use.

4. Identify missed opportunities

Think beyond the features currently implemented.

For each application or workflow, ask:

* What repetitive actions does the user perform?
* Where does the user leave their current application to accomplish something?
* What information does the user repeatedly copy and paste?
* What tasks require navigating multiple windows or menus?
* What information is already available on screen but requires manual interpretation?
* What could be completed with one interaction instead of several?
* What could happen automatically with appropriate user permission?

Look for opportunities where the application can anticipate the next logical action without becoming intrusive.

Consider both obvious and unconventional improvements.

5. Apply a friction-first evaluation

Evaluate proposed improvements using these criteria:

1. Actions eliminated.
2. Application/context switches eliminated.
3. Time saved.
4. Cognitive load reduced.
5. Reliability of contextual understanding.
6. Degree of interruption introduced.
7. Complexity added to the application.

Challenge features that add more complexity than the friction they remove.

A feature is not automatically valuable because it uses AI, automation, or contextual awareness.

A simple deterministic shortcut that eliminates five clicks may be more valuable than an elaborate AI feature.

6. Red-team your own work

Actively argue against your implementation.

If you were reviewing this application as a skeptical principal engineer and product designer, what would you
reject?

Identify:

* Features that should not have been built.
* Features that are overengineered.
* Interactions that should be simplified.
* Assumptions that need validation.
* Important workflows that have been overlooked.
* Places where the application is solving the wrong problem.
* Potential privacy or security concerns.

Do not soften criticism to protect previous decisions.

7. Produce an actionable assessment

Provide the following deliverables:

A. Implementation justification

A breakdown of significant changes, the problem they solve, the rationale behind the implementation, and any
questionable assumptions.

B. Friction audit

A list of the most significant sources of friction that still exist in the application.

C. Missed opportunities

Specific workflow improvements that would meaningfully advance the product's objective.

D. Simplification opportunities

Things that should be removed, consolidated, automated, or redesigned.

E. Prioritized recommendations

Rank recommendations by expected reduction in user friction versus implementation cost.

F. Hard questions

List the five most difficult questions about the current product direction or implementation that I should be
asking.

Important constraints

* Inspect the actual code and implementation before making claims.
* Reference specific files, functions, components, and implementation decisions wherever possible.
* Distinguish verified problems from hypotheses.
* Do not invent functionality or claim something works without verifying it.
* Do not modify code during this review.
* Do not automatically implement your recommendations.
* Do not give generic UX advice.
* Do not simply summarize what you built.

I want an intellectually honest critique that challenges both the product direction and the engineering decisions.

The ultimate test for every feature is: Does this make using the computer feel more seamless, or have we simply
created another thing the user has to interact with?

## Output

- `docs/review/FRICTION-AUDIT.md` with sections A–F, every claim tagged **verified** (code reference or live test,
  with how) or **hypothesis**. Commit it (`git add docs/review/FRICTION-AUDIT.md`), do not push.
- Optional: a short appendix with Antigravity's independent take and where you disagree with it.
- When the user returns: one short message with the file path, the top 5 recommendations and the 5 hard questions.
