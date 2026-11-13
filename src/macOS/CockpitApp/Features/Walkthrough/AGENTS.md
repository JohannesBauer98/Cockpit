# Walkthrough feature instructions

Module: app.walkthrough. Suite: view.walkthrough. Put pure drafts and operations in State and SwiftUI presentation in Views. Receive DocumentReading/DocumentEditing rather than a concrete session. Depend on AppContracts, AppInterface, DesignSystem and the portfolio libraries; never import a peer Feature target or AppShell. Keep financial rules in Core and copy in AppContracts localization resources.

The Swift package discovers this feature directory automatically. Maintain the smoke suite in tests/macOS/ViewChecks/Walkthrough and regenerate its registry when changing suite registration. Compose the screen in AppShell when ready. Manual verification options include `PP_VIEW_SUITES=view.walkthrough python3 tests/macOS/ViewChecks/check.py`, integrated checks, and an isolated example-portfolio smoke test. Execute only what the user explicitly requests.
