# Application instructions

AppShell owns window/process composition, document sessions, dialogs and background task lifetimes. Each Features/<Name> directory is an independent target with State and Views; peer feature imports are forbidden. DesignSystem owns reusable presentation, shared reporting adapters and split editor implementations. AppContracts owns document protocols, report selections and localization resources; AppInterface is a frozen compatibility bridge for existing screens. New feature state receives DocumentReading/DocumentEditing rather than AppModel or a concrete session.

Keep document writes atomic through the store. Guard asynchronous writes and drafts with document identity and revision, and cancel document work when switching portfolios. Materialized reporting data must never be persisted. Keep financial algorithms in Core. Use English source copy through L10n and German resources under native/Shared/App/AppContracts/Resources. Preserve FinancialValue/FinancialContent privacy rendering.

Use factory/ownership.json for the owning checks. Run `python3 tools/check-app-boundaries.py`, `python3 native/macOS/ViewChecks/check.py`, the relevant native suites and an isolated example-portfolio app smoke test.

A new or changed view adds/updates ScreenshotScenes.swift and .github/factory/scene-map.yml. Capture its scenes with tools/capture-screenshots.py; both launch languages are mandatory. Keep screenshot startup isolated from user portfolios, preferences, credentials and background work.
