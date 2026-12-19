---
trigger: always_on
description: Always run make install and make release after committing code changes in Lens
---

# Install & Release Rule

Whenever you implement and verify code changes in this repository:

1. Run `make test` and confirm all tests pass.
2. Commit your staged task changes (`make release` checks `git diff --quiet HEAD` and requires a clean committed tree).
3. Run `make install` to build and install the updated `Lens.app` locally.
4. Run `make release` to push `origin HEAD` and publish the rolling GitHub release (`r<commits>-<sha>`).

Do not stop at `git commit` / `git push` when shipping code changes — always complete `make install` and `make release` unless the user explicitly says they are building it themselves or only non-code docs/rules files changed.
