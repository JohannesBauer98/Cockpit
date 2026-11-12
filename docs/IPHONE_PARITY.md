# Mac and iPhone workflow verification

Use this inventory when changing a feature on either platform. The iPhone uses
the same portfolio rules, storage and report data, with its own navigation and
touch controls. Test against the public fixture in a fresh database. A route or
a successful build does not establish workflow equivalence.

The table maps the two apps and records which workflows have been exercised
on iPhone. Open items identify variants that still need verification. A
release requires device signing and checks beyond the unsigned build and
simulator evidence.

Platform controls differ where the system expects them to: macOS uses the
customizable sidebar, keyboard commands and Finder; iPhone uses persistent
tabs, the More menu and Files. The app on iPhone checks automatic plans when
opening a portfolio, when returning to the foreground and while active.
Opening a backup copies it into the local app container on iPhone. Opening a
linked file uses the same save and recovery workflow as opening a standalone
iCloud Drive file on Mac. The iPhone simulator test writes a booking to a
linked file in Files and reads it after relaunch. Mac checks cover write-back,
undo and redo, and retaining local edits when the source changes. Live
iCloud transfer between devices still needs a signed device check. A progress
screen covers iPhone file loading. iPhone reopens the most recently opened
file at launch and offers Switch portfolio in More → Manage App. The
iPhone securities directory prepares rows in the background, searches
local records and supports manual entry; provider listing discovery stays
on Mac.
Open the iPhone journal from More → Portfolio → Transactions. It exports
selected entries, while full transaction export is
available under Import & Export. The Overview focuses on portfolio value; the
capital gain breakdown remains in Performance. Language and Data freshness
are in More → Settings. The Performance tab opens the shared return report.
Each security shows the touch-enabled price chart first, then holdings by
portfolio. Long names stay on one header line, and booking and plan actions
sit at the end of the page. Manual quote updates live under More → Manage
App → Settings, and quote CSV import is in Import & Export.

| Area | Mac reference | iPhone workflow or remaining work |
| --- | --- | --- |
| Portfolio lifecycle | AppShell document session, file panels, first-launch guide | Simulator tests cover the bundled synthetic XML, reopening its SQLite database after relaunch, exporting to a local Files folder, switching to an empty portfolio and restoring the saved copy with a new booking intact. The Mac SQLite reader opened that exact export. A separate simulator run also opens a Mac-generated backup in Files and verifies its 59.36 EUR test deposit. The same test cancels an in-place restore preview, then confirms restoration and uses Undo and Redo to switch between the old and restored states. The iPhone guide shares the Mac's six topics. A simulator test opens it before loading a portfolio, skips it, replays it in Settings, visits Allocation and returns to the same step. Still exercise interrupted non-backup imports. |
| Overview | Analysis overview and report settings | Shared value, return and asset mix charts, scope, valuation date and position values. The simulator opens the full holdings list, checks the 8.5-share position and opens its security. It also reaches the first-account form from a new empty portfolio. Verify warning and mixed-currency states on iPhone. |
| Securities | Securities pages and editors | Shared quote editor rules. The iPhone UI test adds a historical and a latest quote, confirms replacing an occupied historical date and deletes the replacement while preserving the latest quote. The iPhone suite adds and removes a security note and confirms a 2:1 stock split, checking the recorded event and adjusted historical quote. The iPhone displays distributions with the shared dividend formatting. A simulator test fetches a synthetic DivvyDiary event and verifies a second fetch is a no-op. The simulator exercises independent historical and latest quotes with a synthetic provider. Mac checks cover provider selection, currency conflicts and freshness rules shared by both apps. The simulator saves a 180.50 EUR price limit, deletes an unused security, and verifies that an existing booking protects a security from deletion. The iPhone editor uses the same historical and latest source configuration and validation as the Mac. The simulator test switches the latest source to Manual and verifies the historical update remains available. Still verify specialist provider fields with representative fixtures, live dividend provider access, reminder attributes and editing an existing note. The simulator exports a historical quote as CSV, deletes it and restores it from Files. It also verifies that the inactive filter follows Settings. |
| Accounts & portfolios | Accounts pages and ledger details | Shared account balances, balance chart, position metrics, reference account and edit rules. Simulator tests verify account creation and editing, deletion of an unused account, protection of an account with bookings, and the depot value, reference balance and journal scope with the overview filtered to cash. The simulator also creates a securities account, deletes it while unused and protects it after a securities transfer. Contextual CSV and PDF previews use the same import services as Mac. Verify inactive portfolio visibility and the system Files picker for contextual imports. |
| Transactions | Booking page, booking editor and corrections | Shared journal and settlement validate scope, period, quote or statement input, charges, FX, and reference accounts. The iPhone UI suite records and reopens a 17.25 EUR deposit, cancels a copy without saving, then duplicates the deposit and confirms that both rows exist. It also previews a standalone inbound delivery reversal and checks the original entry now appears as outbound. The simulator records an FX transfer of 63.19 EUR out and 60.00 CHF in, opens the incoming leg from the outgoing detail, deletes the pair and restores both legs with Undo. A second simulator test transfers 2.5 shares between two securities accounts and opens the linked incoming booking. Exercise the remaining booking variants on iPhone. |
| Performance | Analysis pages and risk/return panels | Shared return chart, chart profile editor and benchmark evaluation. The Mac view checks cover saved profiles and benchmark results. The iPhone simulator compares a selected security and portfolio using the same benchmark chart as the Mac. A touch pins a date and displays the available return; a missing benchmark observation is shown as a dash. The simulator switches the shared risk scatter plot to semivolatility, adds a benchmark, shows the unit risk line and finds the maximum drawdown metric. A separate walkthrough verifies the 12.34 EUR contribution from dividends and opens both the original income booking and a security from their respective performance lists. Still verify a saved benchmark profile and the other metrics with custom periods and weighted scopes. |
| Allocation | Allocation page and taxonomy/rebalancing editors | Shared holding, actual and target charts, weight validation and rebalancing rules. The iPhone UI suite creates two target subgroups, assigns a security and a cash account, displays both distributions and calculates a general proposal. It excludes the cash account, calculates an investment and a withdrawal with Simple Assignment, then renames and deletes the classification. Verify the inactive asset filter in this editor. |
| Investment plans | Plans page and schedule/plan editors | Shared form and schedule validation, including weekly intervals, fee and tax limits, and protection against a stale draft. The iPhone UI test creates a deposit plan, previews its due date, generates a linked 42 EUR booking and verifies that deleting the plan keeps the booking in the journal. The iPhone suite creates a 50 EUR purchase plan from the security detail, reopens the portfolio and opens its linked buy and cash leg. A second reopen does not duplicate the booking. The suite also reopens a portfolio with three automatic plans and finds 14.62 EUR interest, a 17.27 EUR withdrawal and a 27.81 EUR inbound delivery without a cash leg. A separate review simulator run exercised the foreground return. |
| Dashboards | Dashboard pages, editors and profile management | Shared report queries, charts, heatmaps, widget options and chart profile editor. The iPhone UI test creates a profile, assigns it explicitly to a value chart, moves the widget to a second column and verifies the saved position, label and profile. Still exercise widget types beyond the value chart, scope and interval changes, warnings, and imported layouts. |
| Watchlists | Watchlist pages and membership editor | Shared watchlist membership, candidate search and saved order. The iPhone UI test creates a list, finds a security by name, opens it from the combined view, then renames the list, removes its member and deletes the list without deleting the security. A simulator test refreshes historical quotes from a watchlist with a provider listing and a manual security. After switching portfolios and reopening, the shared automatic refresh fills the latest quote without losing the historical one. |
| Trades | Trades pages and filters | The iPhone uses the shared status, outcome and search filters and preserves the selection when returning from a detail. A simulator test opens an open trade and its buy, sells the remaining 8.5 shares for 1,700 EUR, then finds the closed trade and opens its sale. Verify outcome filters, warnings, and custom period and scope combinations on iPhone. |
| Payments | Payment page, matrix and calendar | Shared payment chart, calendar heatmap, matrix and DivvyDiary update command for active securities. A simulator test changes the chart to the cumulative annual view, exports the matrix through Files, opens the 2025 calendar, and follows the 12.34 EUR dividend to its booking. The exported CSV was read back and contained the expected amount. Verify the remaining payment modes, reporting filters and bulk dividend updates. |
| Account groups | Group pages and weight editor | The iPhone UI suite creates a group with a cash account and a securities account, changes the cash weight, opens the group journal, applies the group report scope and deletes the group. Shared validation preserves group references and XML restrictions. Still exercise changing members of a saved group and round-tripping a weighted group through Files. |
| Currencies | Currency history and converter | Shared rate chart and conversion validation. The simulator downloads synthetic ECB observations, selects EUR/CHF and a three-month window, verifies conversion and its inverse (95.00 CHF and 105.26 EUR), and rejects an input with four fractional digits. Verify the conversion date and selected-window CSV export in Files. |
| Import & export | Transfer pages and contextual import panels | The iPhone UI suite verifies custom CSV headers and a Flex file with two source accounts, rejecting a reused destination and checking the booked destination. A CSV opened from a cash account keeps that destination locked and records a 24.78 EUR deposit in its journal. A generated Nordax PDF uses PDFKit and the shared statement parser to create a linked transfer of 28.37 EUR to the selected counter account. These tests inject synthetic files at the Files picker boundary. The shared native suite checks Flex against the pinned PP oracle. The iPhone backup and PP XML tests use the actual Files save and open dialogs. The XML test exports a 73.21 EUR deposit, cancels replacement of a nonempty portfolio, then confirms replacement and finds the deposit. The simulator also verifies that a named CSV transfer routes to the two accounts in the file and that reimporting it disables the duplicate commit. Still exercise the remaining formats through Files, securities account launches, CSV presets and stale commits end to end. |
| Settings | Settings, authentication and provider services | Simulator tests verify German launch and privacy masking and preserve a change to German after relaunching with English system language. A local Safari callback with a synthetic token endpoint exercises PP ID sign-in and sign-out, and Cockpit cancels a pending local callback without writing to Keychain. The simulator verifies the inactive asset setting and saves, reopens and removes a synthetic Nasdaq Data Link key in its Keychain using a locally signed test build. Quotes and exchange rates record retrieval times per portfolio. Verify Safari dismissal and real PP ID access on an iPhone, plus portfolio settings and update/error states. |

Verify shared components on the Mac and iPhone with equivalent data and period
settings. Check chart selection, axes, legends, missing-value behavior and
privacy. Verify the iPhone in English and German, Light and Dark appearance,
and at a narrow width and larger text size. Record visible interaction evidence
separately from headless assertions and screenshot captures.

Review captures on iPhone SE at Accessibility Medium confirmed the full
German benchmark name and the active tab contrast in Dark appearance.
The comparison chart was also exercised with a touch selection on iPhone.

On November 10, 2026, all 40 simulator scenarios were verified on iPhone 17e
with iOS 27.2: 37 passed in the complete run, and the price limit, trade and
weighted group scenarios passed separately after their test gestures were
adjusted. The application code was the same in those runs. The unsigned
iPhone device build and the macOS verification gate passed.

The November 10 follow-up compared actions, report scopes and file flows in the
15 sections. The table below records the workflows and results from that run.
The current iPhone behavior is described above.

| Workflow | Follow-up and evidence |
| --- | --- |
| Global search | Both apps use the same search index. The Mac opened the 12.34 EUR test dividend from search after importing nine entries into an isolated database. On iPhone, a test opens a securities account and a transaction from search and verifies that the hidden amount cannot be used to find the transaction. |
| Journal | Sort and reset filters, export the current view or a selection, and review a multi-row deletion before applying it. An iPhone test saved both exports through Files and deleted only the selected rows. The CSV files were read back: the full view contained nine rows, and the selection contained only the 1.23 EUR fee and the 12.34 EUR dividend. |
| Securities and ledger details | Browse holdings or the security directory, filter by watchlist or status, and apply quote, dividend, watchlist or status actions to selected securities. Security details show positions and offer context-specific transactions. Quote history includes sorting, high, low and volume when present. The simulator exercised holdings, an editor with its security preselected, deactivation, the quote action staying unavailable with an empty selection, independent ledger and journal scopes, and separate latest and historical quotes. |
| Account groups and allocation | Group details show weighted member values, positions and the shared wealth and return chart independently of the main scope. Allocation shows the actual and target figures and their difference at the valuation date. Rebalancing takes the selected taxonomy and requires the entire portfolio scope. Simulator tests exercise the weighted group and journal, verify that the holding's quantity is masked in its accessibility label, and exercise the classification and rebalancing flow. |
| Overview and market data | The overview shows the shared capital gain and offers manual recalculation from report settings. Review quote and ECB rate dates, expected dates, warnings and retrieval times. A simulator test recalculates the overview and verifies the June 30, 2025 quote used in valuation. Another test reviews and corrects the currency of a recognized, unbooked Yahoo index using its stored USD values. That flow uses the same repair rule as Mac and makes a local backup before applying. |
| Portfolios and PDF imports | Close a portfolio, reopen it from recents, locate a missing backup in Files, or remove an entry from recents. Choose the language before opening a portfolio. A simulator test closes and reopens the example, then removes the entry from recents while keeping the portfolio open. The account PDF test removes an invalid second file from the selection before importing the valid statement. |

The follow-up passed the Mac verification gate, an unsigned iPhone device
build, and all 46 iPhone UI scenarios across two simulator batches and focused
reruns on iOS 27.2. The focused runs cover the final changes to overview
recalculation, quote selection and group privacy. The open variants in the
inventory still apply unless covered by the follow-up. Simulator evidence does
not verify physical-device signing, live PP ID, VoiceOver, or every provider
and import format.

Follow-up UI review:

- **Components and patterns — Verified:** Shared search, report rules, chart
  components, formatters and file services were reused. The UI guide now
  records bulk selection, market data dates and correction previews.
- **Languages and values — Verified:** Reviewed changed screen captures in
  English and German, confirmed the localized valuation date, and read the
  exported journal amounts back from both CSV files.
- **Privacy — Verified for selected workflows:** The simulator checks hidden
  amounts in search and hidden quantities in account group accessibility
  labels. The German privacy test also passes. This is not a VoiceOver audit.
- **Content states — Verified for selected workflows:** Checked an empty
  selection, a correction preview, and removing an invalid PDF while keeping
  the valid statement ready to import.
- **Layout and access — Verified for selected workflows:** Exercised search
  and opening a transaction with Return on Mac and the affected tap and Files
  flows on iPhone. Reviewed five German scenes on iPhone SE at Accessibility
  Medium and the overview in Dark appearance. Mac resizing and a complete
  VoiceOver walkthrough remain open.

On November 11, 2026, the iPhone layout refinement covered the overview,
securities directory, journal, performance, allocation, security details,
More, transaction editor, and import review. The Mac verification gate, the
iPhone device build, and 20 targeted iPhone UI scenarios passed across
separate runs. The Mac UI and shared chart rendering stayed unchanged.

- **Components and patterns — Verified:** The iPhone layouts use the shared
  charts, formatters, booking and import services. The UI guide documents
  compact controls, accessible row layout and the fixed task footer.
- **Languages and values — Verified for selected workflows:** Captured the
  nine changed screens in English and German. Read back the two journal
  exports: nine rows in the current view, and only the fee and dividend in
  the selection.
- **Privacy — Verified for selected workflows:** The German privacy scenario
  passed. Captures show masked overview amounts and a chart without amount
  labels. A complete VoiceOver audit remains open.
- **Content states — Verified for selected workflows:** Exercised the empty
  portfolio, booking validation, PDF selection with an invalid file, and CSV
  duplicate protection. Confirmed that sorting the journal by amount removes
  month headings and resetting the sort restores them.
- **Layout and access — Verified on iPhone Simulator:** Reviewed Light and
  Dark appearance. Captured seven German scenes on iPhone SE at Accessibility
  Medium and inspected the journal and import preview at that size. Tested
  touch, keyboard entry, fixed Save and Import actions, and the Files picker.
  Physical-device layout and Mac-specific layout checks were outside this
  iPhone UI change.
