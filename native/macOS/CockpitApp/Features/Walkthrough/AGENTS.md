# Walkthrough feature instructions

Module: app.walkthrough. Suite: view.walkthrough. Put pure drafts and operations in State and SwiftUI presentation in Views. Receive DocumentReading/DocumentEditing rather than a concrete session. Depend on AppContracts, AppInterface, DesignSystem and the portfolio libraries; never import a peer Feature target or AppShell. Keep financial rules in Core and copy in AppContracts localization resources.

The Swift package discovers this feature directory automatically. The smoke suite is created in native/macOS/ViewChecks/Walkthrough; run `python3 tools/generate-view-registry.py`, then `PP_VIEW_SUITES=view.walkthrough python3 native/macOS/ViewChecks/check.py`. Compose the screen in AppShell when ready. Done when state, integrated checks and the isolated example-portfolio smoke pass.
