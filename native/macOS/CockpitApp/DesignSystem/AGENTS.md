# DesignSystem instructions

Mac presentation components and editor hosts. Put portable report data and editor rules in AppPresentation and shared charts in AppCharts. Depend only on AppContracts, AppInterface and the portfolio libraries; never import a Feature target. Keep Core financial algorithms independent of presentation. Editor implementations live in separate files.

Run `python3 native/macOS/ViewChecks/check.py` and the integrated native checks. Done when document-stamp, persistence, lifecycle, localization and example-portfolio smoke checks pass.
