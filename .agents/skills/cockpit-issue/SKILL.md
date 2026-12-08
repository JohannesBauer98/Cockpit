---
name: cockpit-issue
description: Draft, open, or triage a Cockpit GitHub issue with source-based UI design images for visible changes, observable acceptance criteria, review evidence, and a maintainer-selected implementation route.
---

# Prepare the issue

Use the structure in [the issue form](../../../.github/ISSUE_TEMPLATE/cockpit-change.yml)
for features, defects, and maintenance. Search open issues for duplicates before
opening one. Describe the affected workflow, current and expected behavior,
platforms, scope, and checkable acceptance criteria. For a defect, include the
smallest reproducible scenario with synthetic data. Specify the screenshot scenes
or representative input and results a reviewer should compare.

When drafting, opening or refining an issue that changes what a user sees or
how they interact, include a **Proposed UI** image for each affected
platform. For a platform-specific workflow, explain its scope. Omit images
for internal changes. Ground each design in the owning SwiftUI view or the
closest existing screen for a new route. Link the reference view in the issue
and use an existing public screenshot when available. Follow the
[UI guidelines](../../../docs/contributing/ui-guidelines.md) and
[component catalog](../../../docs/contributing/ui-components.md).

Read the owning SwiftUI view and the components it uses before preparing the preview.
Render the proposed screen or changed region as an image with legible labels,
synthetic values and the actual platform's navigation, styling and controls.
Show the state that demonstrates the acceptance criterion. For a changed
interaction, show the result of the action. Embed the image in the proposal
and identify it as a design. For a local draft, deliver the image alongside
the text. During hosted triage, supply temporary Swift edits to the actual views
and their screenshot scenes. Select the most representative after scene first
for each affected platform. The runner builds the proposed Mac or iPhone app,
captures that scene with synthetic data, and publishes the PNG. Incorporate
review feedback in the images accompanying each revised proposal.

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
