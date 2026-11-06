# PortfolioCore

Pure portfolio models and calculations shared by the app, importers, and command-line tools.

| Area | Responsibilities |
| --- | --- |
| [Models](Models/) | Document models and persisted field contracts |
| [Ledger](Ledger/) | Transaction FX, delivery reversal, stock splits, and dividend events |
| [Planning](Planning/) | Investment-plan schedules and generated bookings |
| [Valuation](Valuation/) | Decimal arithmetic, exchange rates, positions, and price history |
| [Reporting/Allocation](Reporting/Allocation/) | Taxonomy allocation and rebalancing |
| [Reporting/Dashboard](Reporting/Dashboard/) | Chart profiles, timelines, and dashboard metrics |
| [Reporting/Performance](Reporting/Performance/) | Returns, risk, attribution, cash flows, and trades |
| [Reporting/Scope](Reporting/Scope/) | Report selection, portfolio groups, and weighted calculations |

All folders compile into the same Swift target. The package exposes its existing API through `import PortfolioCore`.
