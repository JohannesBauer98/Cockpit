# Securities feature instructions

Own securities state and presentation. Depend on AppContracts, the compatibility AppInterface, DesignSystem and the portfolio libraries; never import another Feature target or AppShell. New state receives DocumentReading/DocumentEditing, with test doubles in UITests/Securities. Keep financial rules in PortfolioCore and translations in AppContracts resources.

Maintain state and view scenario coverage. Manual verification options are `python3 tests/macOS/ViewChecks/check.py`, relevant native module checks, and an isolated example-portfolio smoke test. Execute only what the user explicitly requests; these are not automatic completion requirements.
