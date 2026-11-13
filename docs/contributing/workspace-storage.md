# Workspace storage


`work/` and `.local/` are ignored and excluded from release archives. Use these locations from the repository root:

| Location | Purpose and lifetime |
| --- | --- |
| `work/pp-<version>/` | Retained upstream source for the pinned comparison baseline; do not remove during scratch cleanup. |
| `work/experiments/<topic>/` | Temporary probes and drafts for an active task. Remove when the task is complete after reviewing unique work. |
| `work/runs/<date>-<topic>/` | Temporary logs and renderings from one run. Keep the outputs actually cited as evidence before removing a run. |
| `.local/oracle/` | Local oracle toolchain, compiled harnesses, and generated comparison inputs, including `pp-calendar-reference.txt` used by `tools/oracle/CalendarCheck.swift`. |
| `.local/evidence/historical/work/` | Original local logs cited by historical comparisons; preserve their bytes and recorded hashes. |
| `.local/drafts/` | Unmerged implementation drafts retained for review before removal. |
| `.local/plans/` | Local proposals retained for review; maintained contributor documentation belongs in `docs/`. |
| `.local/cleanup/<date>/` | Verified compressed backup and file manifest from a cleanup. By default, retain for at least 30 days and review unique drafts before removing; the owner may explicitly request earlier removal. |

Use descriptive topic names and dated run directories instead of accumulating `final`, `repeat`, and numbered copies in the root of `work/`. Refer to maintained sources and fixtures rather than copying entire source trees into experiments. Put reusable runners in `tools/` and reviewed public fixtures and comparisons in `src/reference/`, retaining provenance and license notices. Keep private inputs and results in `.local/`.

Before moving cited evidence, verify its hash, update the storage path in the comparison, and preserve the original execution date and all input, source, and binary hashes. A storage migration is not a new verification run. Historical local evidence is not expected to be present in a fresh checkout.

A cleanup manifest records each original file's path, size, SHA-256, action, and retained location or archive member. To restore an archived experiment, extract only the selected members into a separate directory, verify their hashes against the manifest, and review them before returning them to `work/experiments/`. Archived one-off patch scripts are historical material and must not be rerun without review. Do not expire cleanup backups automatically.
