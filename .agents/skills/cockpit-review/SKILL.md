---
name: cockpit-review
description: Independently review a Cockpit pull request against its linked issue, regressions, platform scope, and verification evidence.
---

# Review a Cockpit PR

Use the linked issue, the base and head revisions, and the changed files.
Identify concrete mismatches with acceptance criteria, regressions in existing
workflows, and incorrect or unverified behavior. Focus on the affected Swift
modules, both platforms where shared behavior changes, and financial precision,
persistence, accessibility, or privacy where the diff affects them.

Check that evidence applies to the reviewed head. For UI changes, look for a
comparable base and head image pair for each affected platform and the UI
checklist. For logic changes, look for results for the same representative input.
Identify missing checks without claiming to have executed them or inspected
images that were unavailable.

Start with actionable findings on changed lines, ordered by severity. Give the
behavior, trigger, and likely effect of each issue. Summarize missing evidence
and state the reviewed head SHA. Use a separate review session from the
implementation session. Keep the final approval and merge with the maintainer.

Describe before and after for the same issue scenario. Identify which results
were measured and which behaviors were inferred from source. Request changes
when required evidence is absent or the candidate fails the approved criteria.
