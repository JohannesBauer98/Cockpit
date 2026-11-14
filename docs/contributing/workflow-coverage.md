# Mac and iPhone workflow coverage

Both apps consume the same portfolio rules, storage and shared workflow services.
The table identifies source ownership and executable scenario definitions. A
defined scenario does not establish that this branch passes it. Prior execution
notes remain in [recorded evidence](workflow-evidence.md); no checks were run for
the architecture refactor.

All check execution follows the [repository workflow](../../AGENTS.md#workflow).
Use the public synthetic fixture and a separate database. See
[verification](verification.md) for commands and platform scope.

| Workflow | Shared owner | Mac presentation | iPhone scenarios | Open verification |
| --- | --- | --- | --- | --- |
| Portfolio lifecycle, backups and XML | AppSession | AppShell | PortfolioScenarios, ImportsScenarios | Interrupted imports, signed-device iCloud |
| Overview and report settings | AnalysisState | Analysis | ReportsScenarios | Mixed currencies and warning states |
| Securities, quotes and dividends | MarketDataState, AppPresentation/Securities | Securities | SecuritiesScenarios | Specialist providers, live credentials, existing-note edits |
| Accounts and groups | AppPresentation/Accounts, Core ledger | Accounts | PortfolioScenarios, BookingsScenarios | Inactive assets, edited group membership, weighted XML |
| Transactions and transfers | BookingsState, Core ledger | Bookings | BookingsScenarios | Remaining booking variants |
| Performance, risk and trades | AnalysisState | Analysis | ReportsScenarios | Saved benchmarks, weighted/custom periods, outcome filters |
| Allocation and rebalancing | AppPresentation/Allocation | Allocation | PlanningScenarios | Inactive asset filter |
| Investment plans | PlanningState | Planning | PlanningScenarios | Physical-device foreground lifecycle |
| Dashboard profiles and layouts | AppPresentation/Dashboards | Dashboards | ReportsScenarios | Additional widgets, imported layouts and warnings |
| Watchlists | AppPresentation/Securities | Securities | SecuritiesScenarios | Provider failures and cancellation |
| Payments | PaymentsState | Payments | ReportsScenarios | Remaining modes and bulk dividends |
| Currency history and converter | MarketDataState, AppPresentation/Currencies | Currencies via CurrencyWorkspace | ReportsScenarios | Conversion date and window CSV export |
| CSV, Flex and PDF import | ImportsState, ImportKit, PortfolioIO | Imports | ImportsScenarios | More formats through Files, presets, stale commits |
| Settings, privacy and sign-in | AppContracts, PortfolioMarketData | Settings | SettingsScenarios | Real PP ID, Safari dismissal, update errors |

Scenario files live in [the iPhone UI suite](../../tests/iOS/CockpitPhoneUITests).
They extend the same XCTestCase and retain existing test method identifiers.
Mac feature state and service definitions live in
[ViewChecks](../../tests/macOS/ViewChecks/README.md). The new shared service suite
defines revision rejection, cancellation, idempotent quote updates and preserved
report defaults for both platform policies.

## Known platform differences

- Online security discovery remains Mac-only; iPhone supports manual provider
  symbol entry. Existing provider identifiers are preserved.
- Desktop and phone report defaults and custom-period anchors retain their
  previous behavior. Aligning these requires a separate financial comparison.
- File panels, Files pickers, Safari presentation and scene lifecycle belong
  to their platform targets.

When a run is explicitly requested, record the revision, fixture, command,
platform, language, result and evidence path. Keep headless assertions, visible
interactions and captures distinct. Simulator coverage does not establish
signing, live iCloud transfer or physical-device accessibility.
