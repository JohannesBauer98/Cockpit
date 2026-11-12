# Application instructions

AppShell owns window/process composition, document sessions, dialogs and background task lifetimes. Each Features/<Name> directory is an independent target with State and Views; peer feature imports are forbidden. DesignSystem owns reusable presentation, shared reporting adapters and split editor implementations. AppContracts owns document protocols, report selections and localization resources; AppInterface is a frozen compatibility bridge for existing screens. New feature state receives DocumentReading/DocumentEditing rather than AppModel or a concrete session.

Keep document writes atomic through the store. Guard asynchronous writes and drafts with document identity and revision, and cancel document work when switching portfolios. Materialized reporting data must never be persisted. Keep financial algorithms in Core. Use English source copy through L10n and German resources under src/Shared/App/AppContracts/Resources. Preserve FinancialValue/FinancialContent privacy rendering.

Manual verification options include `python3 tools/check-app-boundaries.py`, `python3 tests/macOS/ViewChecks/check.py`, the relevant native suites, and an isolated example-portfolio smoke test. Execute only the scope explicitly requested by the user.

A new or changed view adds/updates ScreenshotScenes.swift. When screenshot capture is requested, use tools/capture-screenshots.py in both languages unless the user narrows the scope. Keep screenshot startup isolated from user portfolios, preferences, credentials and background work.
