# Mac and iPhone workflow verification

Use this inventory when changing a feature on either platform. The iPhone uses
the same portfolio rules, storage and report data, with its own navigation and
touch controls. Test against the public fixture in a fresh database. A route or
a successful build does not establish workflow equivalence.

The table tracks the remaining verification and implementation in the current
iPhone port. Replace each open item with evidence as its workflow is completed.
A release does not follow from unsigned builds or simulator evidence.

| Area | Mac reference | iPhone workflow or remaining work |
| --- | --- | --- |
| Portfolio lifecycle | AppShell document session, file panels, first-launch guide | Simulator tests cover the bundled synthetic XML, reopening its SQLite database after relaunch, exporting to a local Files folder, switching to an empty portfolio and restoring the saved copy with a new booking intact. The Mac SQLite reader opened that exact export. A separate simulator run also opens a Mac-generated backup in Files and verifies its 59.36 EUR test deposit. The same test cancels an in-place restore preview, then confirms restoration and uses Undo and Redo to switch between the old and restored states. Still exercise interrupted non-backup imports and the first-run tour. |
| Overview | Analysis overview and report settings | Shared value/return chart, period, as-of date, scope and positions. Verify asset mix, warnings, empty-state entry actions and the full holdings drill-down. |
| Securities | Securities pages and editors | Shared quote editor rules. The iPhone UI test adds a historical and a latest quote, confirms replacing an occupied historical date and deletes the replacement while preserving the latest quote. Verify discovery and provider configuration, dividend/attribute/event editing, stock splits, CSV actions and inactive visibility. |
| Accounts & portfolios | Accounts pages and ledger details | Shared account balances, balance chart, position metrics, reference account and edit rules. Simulator tests verify account creation and editing, deletion of an unused account, protection of an account with bookings, and the depot value, reference balance and journal scope with the overview filtered to cash. Still exercise portfolio creation and deletion, inactive visibility, and contextual imports through Files. |
| Transactions | Booking page, booking editor and corrections | Shared journal and settlement validate scope, period, quote or statement input, charges, FX, and reference accounts. The iPhone UI suite records and reopens a 17.25 EUR deposit. Still exercise all supported booking types and paired transfers on-device, copy/cancel/delete, correction and undo. |
| Performance | Analysis pages and risk/return panels | Shared return chart, chart profile editor and benchmark evaluation. The Mac view checks cover saved profiles and benchmark results. On iPhone, verify a saved benchmark in the visible chart, drawdown/risk, contribution detail, scopes and drill-down. |
| Allocation | Allocation page and taxonomy/rebalancing editors | Shared holding, actual and target charts, weight validation and rebalancing rules. The iPhone UI suite creates a classification and subgroup, assigns a security, displays both distributions and calculates a proposal. Verify editing and removing an existing classification, inactive asset filters and exclusions, cash inflows and withdrawals, and the simple calculation method. |
| Investment plans | Plans page and schedule/plan editors | Shared form and schedule validation, including weekly intervals, fee and tax limits, and protection against a stale draft. The iPhone UI test creates a deposit plan, previews its due date, generates a linked 42 EUR booking and verifies that deleting the plan keeps the booking in the journal. Verify automatic execution while active, and exercise purchase, delivery, withdrawal and interest plans on iPhone. |
| Dashboards | Dashboard pages, editors and profile management | Shared report queries, charts, heatmaps, widget options and chart profile editor. The iPhone UI test creates a profile, assigns it explicitly to a value chart, moves the widget to a second column and verifies the saved position, label and profile. Still exercise widget types beyond the value chart, scope and interval changes, warnings, and imported layouts. |
| Watchlists | Watchlist pages and membership editor | Shared watchlist membership, candidate search and saved order. The iPhone UI test creates a list, finds a security by name, opens it from the combined view, then renames the list, removes its member and deletes the list without deleting the security. Verify watchlist-wide quote updates and the inactive setting in the iPhone UI. |
| Trades | Trades pages and filters | Verify open/closed trades, values and warnings, linked transactions, period/scope and detail. |
| Payments | Payment page, matrix and calendar | Shared chart and payment cells; verify chart, matrix, calendar, related bookings, export, filters and cumulative semantics. |
| Account groups | Group pages and weight editor | The iPhone UI suite creates a group with a cash account and a securities account, changes the cash weight, opens the group journal, applies the group report scope and deletes the group. Shared validation preserves group references and XML restrictions. Still exercise changing members of a saved group and round-tripping a weighted group through Files. |
| Currencies | Currency history and converter | Shared currency chart; verify pair, time window, conversion date, rate updates, selected period export and invalid-rate handling. |
| Import & export | Transfer pages and contextual import panels | The iPhone UI suite verifies custom CSV headers and a Flex file with two source accounts, rejecting a reused destination and checking the booked destination. These tests inject synthetic files at the Files picker boundary. The shared native suite checks Flex against the pinned PP oracle. The iPhone backup test uses the actual Files save and open dialogs. Still exercise the other formats through Files, contextual import launches, CSV presets and named/transfer destinations, PDF counterpart routing, duplicates, cancellation, stale commits and matching exports end to end. |
| Settings | Settings, authentication and provider services | Simulator tests verify German launch and privacy masking. Exercise English and German settings changes, inactive assets, portfolio settings, provider keys, PP ID sign-in/cancel/sign-out, and update/error states. |

Verify shared components on the Mac and iPhone with equivalent data and period
settings. Check chart selection, axes, legends, missing-value behavior and
privacy. Verify the iPhone in English and German, Light and Dark appearance,
and at a narrow width and larger text size. Record visible interaction evidence
separately from headless assertions and screenshot captures.
