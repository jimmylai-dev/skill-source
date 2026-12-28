---
name: verification-before-completion
description: Use when about to claim work is complete, fixed, or passing, before committing or creating PRs - requires running verification commands and confirming output before making any success claims; evidence before assertions always
---

# Verification Before Completion

Before you say that work is complete, fixed or passing, or commit it or open a PR, run the command that proves the claim, read its exit code and failure count, and report what it showed. A result from earlier in the session counts only if nothing it covers has changed since. If the check fails or can't be run, say that instead.

Some evidence looks sufficient but isn't:

| Claim | Evidence | Not enough |
|-------|----------|------------|
| Tests pass | Test output with 0 failures | An earlier run, before later edits |
| Linter clean | Linter output with 0 errors | A partial check |
| Build succeeds | Build command exits 0 | A clean linter, which doesn't compile |
| Bug fixed | The original symptom no longer occurs | The code changed |
| Regression test works | It fails with the fix reverted and passes with it restored | It passes once |
| Agent completed | The VCS diff shows the change | The agent reports success |
| Requirements met | Each requirement checked against the plan | Tests pass |
