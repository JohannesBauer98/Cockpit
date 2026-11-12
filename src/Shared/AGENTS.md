# Shared source instructions

Start with the owning target's instructions. Put financial rules in PortfolioCore and
keep IO, storage and market data adapters independent of each other. App targets and
the CLI compose these modules. Shared app code owns the document session, portable
workflow state, formatting, localization and shared charts. Keep platform navigation,
system dialogs and layout in the respective app. Keep state independent of UI frameworks.

For explicitly requested verification of shared changes, include both platforms unless the user narrows the scope. The [target map](README.md) lists the shared modules.
