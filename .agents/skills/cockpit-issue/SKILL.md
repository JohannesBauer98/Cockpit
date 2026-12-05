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

During triage, record exactly one route, `run:local` or `run:mac`, from the
maintainer's choice. Either route works for every type of change. Apply
`status:ready` when the expected behavior and verification scope are agreed.
Labels record decisions. The maintainer starts the Codex chat or private
workflow separately. Return the issue link for that handoff.

Open or update the GitHub issue when the user requests that action. Use
[the factory runbook](../../../docs/contributing/software-factory.md) for
route labels and launch instructions.
