# {{TYPE}} feature instructions

Module: {{MODULE}}. Suite: {{SUITE}}. Put portable drafts and operations in a shared package target and SwiftUI layout in each app. Keep the Mac implementation in Views and add the equivalent iPhone flow in CockpitPhoneUI. Receive DocumentReading/DocumentEditing rather than a concrete session. Depend on AppContracts, AppInterface, DesignSystem and the portfolio libraries; never import a peer Feature target or AppShell. Keep financial rules in Core and copy in AppContracts localization resources.

The Swift package discovers this feature directory automatically. The smoke suite is created in native/macOS/ViewChecks/{{TYPE}}; run `python3 tools/generate-view-registry.py`, then `PP_VIEW_SUITES={{SUITE}} python3 native/macOS/ViewChecks/check.py`. Compose the screen in AppShell when ready. Done when shared state, the Mac checks, both iPhone builds and isolated workflows on Mac and iPhone pass.
