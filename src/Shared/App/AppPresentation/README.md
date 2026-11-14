# AppPresentation

Shared localized drafts, financial formatting, privacy components and report
adapters. Feature folders identify ownership without introducing dependency
cycles between portable stores. Platform shells own layout and navigation.

- Accounts, Securities, Imports, Planning and Allocation hold shared editor
  drafts, input parsing and presentation values.
- Analysis, Payments and Dashboards adapt Core reports for both apps.
- DashboardReports owns cache and dispatch; report families live in separate
  extensions beside it.
- Formatting, privacy and global search remain at the target root.

Do not import platform UI frameworks or feature targets. Reusable state that
performs document commands belongs in FeatureState and depends on
AppContracts. Keep financial calculations and exact money rules in Core.
