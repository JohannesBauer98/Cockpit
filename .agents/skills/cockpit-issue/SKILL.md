---
name: cockpit-issue
description: Draft, open, or triage a Cockpit GitHub issue with observable acceptance criteria, review evidence, and a maintainer-selected implementation route.
---

# Prepare the issue

Use the structure in [the issue form](../../../.github/ISSUE_TEMPLATE/cockpit-change.yml)
for features, defects, and maintenance. Search open issues for duplicates before
opening one. Describe the affected workflow, current and expected behavior,
platforms, scope, and checkable acceptance criteria. For a defect, include the
smallest reproducible scenario with synthetic data. Specify the screenshot scenes
or representative input and results a reviewer should compare.

Opening an issue starts its first proposal in the **Cockpit issues** workflow.
Use `status:to-refine` to request a revision. Consider the prior proposal and relevant comments. Include
observable acceptance criteria and a concrete before/after comparison.
Select matching capture scenes for each affected UI platform and choose a
comparable baseline scene for a new screen. Post the proposal for
`status:needs-approval`. Summarize substantive revisions in each new proposal.

The owner sets `status:ready` to approve the latest proposal and selects
exactly one route, `run:local` or `run:runner`. Keep the type and scope
labels. For `run:local`, hand the approved definition to the local Codex
session. For `run:runner`, the second of `status:ready` and `run:runner`
starts implementation automatically. A new refinement revokes approval. A change to the
issue title or body needs a new definition.

Open or update the GitHub issue when the user requests that action. Use
[the factory runbook](../../../docs/contributing/software-factory.md) for
route labels and launch instructions.
