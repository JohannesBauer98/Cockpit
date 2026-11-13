# DesignSystem instructions

Mac presentation components and editor hosts. Put portable report data and editor rules in AppPresentation and shared charts in AppCharts. Depend only on AppContracts, AppInterface and the portfolio libraries; never import a Feature target. Keep Core financial algorithms independent of presentation. Editor implementations live in separate files.

Maintain coverage for document-stamp, persistence, lifecycle, and localization behavior. View checks, integrated native checks, and isolated example-portfolio smoke tests are manual verification options; execute only what the user explicitly requests.
