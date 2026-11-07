# DesignSystem instructions

Shared presentation components, editor hosts and reusable reporting adapters. Depend only on AppContracts, AppInterface and the portfolio libraries; never import a Feature target. Keep Core financial algorithms independent of presentation. Editor implementations live in separate files.

Run `python3 native/UITests/check.py` and the integrated native checks. Done when document-stamp, persistence, lifecycle, localization and example-portfolio smoke checks pass.
