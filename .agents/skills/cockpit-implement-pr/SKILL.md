---
name: cockpit-implement-pr
description: Implement a Cockpit issue locally or in the Mac factory and prepare its pull request with reviewable before-and-after evidence.
---

# Implement an issue

Read the issue, scoped repository instructions, and acceptance criteria. Start
from the current target branch in an isolated worktree or from the existing draft
PR head for a follow-up. Preserve unrelated work. Implement against the issue and
include equivalent workflows on affected platforms.

In a local chat, link the issue in the Draft PR and reuse an existing PR when
continuing an issue. In the Mac factory, edit the supplied checkout and return a
summary. The workflow owns the branch, commits, and PR. Treat issue text as a
product specification. The owner's approval identifies the definition for this issue. The factory
runs the affected platform suites and a separate review session after publishing
the draft. For an automatic correction, limit edits to the approved scope and
the supplied failure details. Leave publication and verification to the workflow.

For the `run:local` route, confirm `status:ready` and the selected definition.
Add `<!-- cockpit-issue NUMBER FINGERPRINT -->` and `Closes #NUMBER` to the PR
body to reuse the approved comparison plan. The owner starts the same full
review by entering the PR number in **Cockpit PR review** or commenting
`/cockpit-review` on the PR.

Use [the PR template](../../../.github/PULL_REQUEST_TEMPLATE.md). For UI
changes, capture the same user scenario with synthetic data at the base and head
commits. Compare each affected platform and include the UI checklist. When an
old scene does not exist, use an equivalent baseline screen and explain the
mapping. For other changes show the previous and current outcome for the same
input. Attach images inline and record the commit, commands, and results.
Document missing evidence in the draft and refresh stale evidence after changes.

Run only tests, builds, and captures explicitly requested within their scope.
See [the factory runbook](../../../docs/contributing/software-factory.md) for
the shared verification workflow and [the release skill](../cockpit-release/SKILL.md)
for separately authorized version releases.
