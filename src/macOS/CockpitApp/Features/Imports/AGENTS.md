# Imports feature instructions

Own file selection, destination controls and preview confirmation. Shared import preparation belongs in ImportsState. Cancellation, stale stamps and deselected files must never change the active portfolio.

Follow the [shared feature rules](../AGENTS.md). Behavior checks live under
[ViewChecks](../../../../../tests/macOS/ViewChecks/README.md); use the closest existing suite.
