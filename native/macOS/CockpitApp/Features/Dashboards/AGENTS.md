# Dashboards feature instructions

Own dashboards state and presentation. Depend on AppContracts, the compatibility AppInterface, DesignSystem and the portfolio libraries; never import another Feature target or AppShell. New state receives DocumentReading/DocumentEditing, with test doubles in UITests/Dashboards. Keep financial rules in PortfolioCore and translations in AppContracts resources.

Run `python3 native/macOS/ViewChecks/check.py` and the relevant native module checks from factory/ownership.json. Done when state checks, the view scenarios and an isolated example-portfolio smoke test pass.
