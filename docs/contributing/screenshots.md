# Screenshots

Capture screens locally with synthetic data only when you choose to run the
commands or explicitly request capture from the agent. A feature or PR does
not require screenshot execution. The [software factory](software-factory.md#5-verify-the-candidate)
can capture both revisions on the Mac runner when explicitly dispatched.

## Local screenshot scenes

Update the relevant scene in `ScreenshotScenes.swift` on Mac or
`PhonePreviewScenes.swift` on iPhone when changing a view. For requested capture,
build the affected app and select the scenes explicitly. Both commands capture
German and English by default with synthetic data. Capture shared UI changes
on both platforms unless the user narrows the scope.

```sh
python3 tools/dev.py build
python3 tools/capture-screenshots.py --list-scenes
python3 tools/capture-screenshots.py --scene dashboard --scene payments-matrix
python3 tools/build-phone.py
python3 tools/capture-phone.py --create --scene overview
```

Use an isolated database to exercise workflows and record interactive checks
separately from screenshot results.

Use `security-detail` for the Mac detail header and `security-edit`,
`security-edit-dark`, `security-edit-privacy`, and `security-new` for the
security editor. Use `security-edit-manual-quotes` on Mac and iPhone to show
the enabled quote update exclusion in the editor.

Use `security-selection` on Mac and iPhone for the selection action bar. On Mac,
`security-selection-multiple`, `security-selection-dark`, and
`security-selection-narrow` cover several rows, Dark appearance, and reduced width.

Use `journal-toolbar`, `journal-toolbar-narrow`, and `journal-toolbar-dark`
for the Mac journal's title, subtitle, result count, filters, and actions.
The narrow scene selects an account so both header actions are visible.
Use `transactions-scope` for the grouped account selector and the active
filter row. Use `transactions-date-filter` on both platforms for a journal
with a custom range and the reset action. On Mac,
`transactions-date-filter-narrow` covers reduced width.

Use `chart-profiles` on Mac and iPhone to see the profile editor with a
synthetic benchmark comparison. On Mac, `chart-profiles-dark` shows the same
editor in Dark appearance.

On iPhone, use `performance-chart-controls`, `transactions`,
`allocation-classifications` and `report-settings` for the report and journal
layouts. Each has a corresponding `-dark` scene.

Use `settings-language` on Mac and iPhone to capture the language setting in
each language. To exercise the switch, change languages in the running app and
check the Settings labels and navigation before leaving the screen. On Mac,
use `settings-wide` and `settings-narrow` to review the Settings panels at both widths.
Use `settings-privacy` on Mac for the Privacy Policy link in General settings. On iPhone,
use `report-settings` for the Settings → Portfolio entry point that contains the Privacy Policy link.

Use `overview-ytd`, `dashboards-glass`, `trades-controls`,
`payments-chart-controls` and `allocation` to review the compact report
controls. In the simulator, the `trades-report-settings`,
`trades-filters` and `allocation-scope-picker`
scenes open their corresponding sheets. Use `overview-dark`, `dashboards-glass-dark`,
`trades-controls-dark`, `payments-chart-controls-dark` and
`allocation-market-values-dark` to review the same controls in Dark appearance.

For compact controls on secondary iPhone screens, use `group-detail`,
`risk-return`, `currency-converter`, `dashboard-editor`,
`classification-editor`, `booking-new`, `pdf-destinations`,
`report-settings` and `quote-refresh`.

On Mac, use `classification-editor-reorder` for the category tree and move
controls, and `classification-editor-saving` for the editor's saving overlay.
For an interactive check, drag a category by its name and by its grip. Try a
row edge to reorder siblings and a row center to nest a category or return it
to the top level. The screenshot scene shows both hierarchy levels.
On iPhone, select a category in `classification-editor` to see the Move Category menu.
Use `classification-editor-main` on both platforms for the actions available when
the top level already holds direct assignments. For a partly assigned security
and an unassigned account, use `allocation-comparison-unassigned` on Mac and
`allocation-classifications-unassigned` on iPhone.

Use `portfolio-updating` on iPhone and Mac for the file update status with the
current report visible. The scene uses the public fixture and a fixed status.
Use `settings-portfolio-saving` for the same status from Settings while the
currency controls are disabled.

Use `group-panels`, `group-panels-dark` and `group-panels-narrow` on Mac for
the account group summary and the side-by-side or stacked report panels.

For Mac page titles, compare `groups-empty` with `groups` and `dashboard-empty`
with `dashboard` to cover fixed headings and context menus. Use `account-import`
for the import page opened from a ledger. On iPhone, compare `overview`,
`performance`, `securities` and `groups` with `overview-report-settings`,
`ledger-report-settings`, `overview-holdings`, `watchlist-all` and
`security-plan-new` for narrow title rows and longer translations.

Use `dashboard-chart-settings` on both platforms for the chart settings
inspector. On Mac, `dashboard-chart-settings-narrow` and
`dashboard-chart-settings-dark` cover reduced width and Dark appearance.
Use `dashboard-editor-library` and `dashboard-editor-library-narrow` for the
initial editor with a full widget library. The page actions, name field and
inspector tabs should all be visible at the same time.
On Mac, `overview-loading`, `performance-chart-controls-loading`,
`allocation-comparison-loading` and `dashboard-chart-settings-loading` hold
the report in its loading layout with public fixture data. On iPhone, use
`overview-loading` and `allocation-loading`.
Use `account-balance-chart`, `account-balance-chart-dark` and
`account-balance-chart-narrow` for the Mac account header and balance card.
Use `account-detail` for its iPhone counterpart.
Use `accounts-recent-transactions`, `account-balance-chart-privacy` and
`ledger-account-edit` for the Mac transaction preview and account editor.
Use `accounts`, `account-detail-privacy` and `account-edit` on iPhone.
Use `ledger-booking-new` on Mac and `account-booking-new` or
`portfolio-booking-new` on iPhone for the scoped transaction editor.
Use `booking-deposit-long-name`, its `-dark` variant, `booking-buy-long-owner`, and
`booking-buy-long-security` on iPhone to review the single-line fade, empty security
and reference-account selections, visible field labels, and aligned picker
symbols with synthetic long names.
Use `ledger-portfolio-new` on either platform for portfolio creation.

Use `trade-inspector`, `trade-inspector-dark`, `trade-inspector-narrow`, and
`trade-inspector-privacy` for the Mac positions table with a selected trade.
Use `trade-detail` for the equivalent iPhone detail.

Use `plan-inline` for the Mac plan overview and inspector after a check with
no due dates. `plan-inline-due-dark` shows a preview with due dates and the
enabled footer, `plan-inline-narrow` shows the stacked layout, and
`plan-inline-privacy` shows hidden amounts and scheduling controls.
Use `plans-empty` for the first-plan state.

Use `sidebar-toolbar-divider` and `sidebar-toolbar-divider-hidden` to compare
the position of the Mac sidebar button with the sidebar shown and hidden.
Use `sidebar-toolbar-divider-dark` for Dark appearance and a narrower sidebar.

Use `currency-converter` on both platforms for the redesigned converter.
On Mac, `currency-converter-dark`, `currency-converter-narrow` and
`currency-converter-privacy` cover appearance, reduced width and hidden values.

Use `performance-chart-controls`, `performance-income-controls`,
`performance-securities-controls`, `risk-chart-controls-dark`, and
`benchmark-chart-controls` to review the Mac scope and period placement.
Use `performance-securities-narrow` to review a long security name, its symbol
tile and the numeric columns in the Mac Security Performance table.
Use `risk-return` on Mac and iPhone to review the data series below the
chart and the Record Transaction plus outside the Overview. On iPhone,
`risk-return-dark` covers the same route in Dark appearance.

Use `securities-holdings-loading`, `payments-chart-loading`,
`payments-matrix-loading`, `performance-securities-loading`, `trades-loading`
and `currency-history-loading` on either platform to inspect report
placeholders. For the balance chart, use `account-balance-chart-loading` on Mac
or `account-detail-loading` on iPhone. Loading scenes hold the pending layout
without delaying report calculations.

The [iPhone preview catalog](../../src/iOS/CockpitPhoneUI/Preview/PhonePreviewScenes.swift) uses the bundled public XML and statement text in a disposable directory and skips background tasks and credential reads.

## README screenshots

Use only synthetic data for public images. `tools/prepare-screenshots.py` derives a
fixed demonstration from the public `src/reference/fixtures/synthetic.xml` skeleton, with
invented fund names, prices, cash flows, allocation targets and dashboard widgets.
It never reads local portfolios and refuses to overwrite its XML output.

The current README gallery uses English captures from the signed Mac debug app
and the iPhone simulator. Capture `estate-overview`, `readme-accounts`,
`estate-design-holdings`, `estate-design-loans`, `estate-design-journal`,
`estate-design-journal-editor`, `estate-design-cash-flow` and `plan-inline-book-month`
for the Mac. Use `tools/capture-phone.py --create` with the `accounts`,
`account-detail` and `plan-book-month` scenes for iPhone. Keep the German captures
with the run evidence and use the English captures for the README image paths.

The November 13, 2026 gallery used the signed local debug build and
reproducible `readme-*` scenes. These load the generated XML into a disposable
SQLite database, set English or German explicitly, and use Light appearance.

```sh
python3 tools/prepare-screenshots.py
python3 tools/dev.py build
python3 tools/capture-screenshots.py --output work/runs/readme-captures \
  --scene readme-overview --scene readme-dashboard \
  --scene readme-allocation --scene readme-payments \
  --scene readme-security --scene readme-accounts \
  --scene readme-journal --scene readme-pdf-import
```

If `.local/screenshots/Cockpit-Demo.xml` already exists, reuse it rather than
rerunning the preparation command. The scenes use a valuation date of
6 November 2026, a one-year overview/security period, and the all-time payment
matrix. The dashboard uses the new two-column preset. The payment inspector
selects the most recent period containing payments; the journal selects the
latest transaction. Allocation shows classifications and actual/target values.

The PDF review scene parses the public synthetic statement text
`src/reference/cases/pdf/genobroker/synthetic-kauf-abgestimmt.txt` twice to
show duplicate review with invented filenames. It exercises the actual preview
view and parsed entries, **not PDF extraction or a real bank document**.

The original eight images map to `overview.png`, `dashboards.png`, `allocation.png`,
`payments.png`, `security.png`, `accounts.png`, `journal.png`, and `pdf-import.png`
in `docs/images/`. Use each scene's `@en.png` capture. The native content view is
1360 × 900 points and renders at 2720 × 1800 pixels; resize to 1360 × 900 pixels:

```sh
sips -Z 1360 work/runs/readme-captures/readme-overview@en.png \
  --out docs/images/overview.png
```

Images contain only the app content, including its status bar, without the
window title bar, desktop or other apps. Aim below 500 KB per image and inspect
every final image and the README rendering before committing. Capture manifests
and logs remain under `work/runs/`; private portfolios must never enter public
images. Keep the existing app icon and iPhone gallery unchanged for a Mac-only
update.
