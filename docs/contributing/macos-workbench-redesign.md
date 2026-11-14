# macOS workbench redesign

## Scope

Implemented on branch **codex/macos-ui-redesign** in the dedicated
cockpit-macos-ui-redesign/Portfolio Performance worktree, based on origin/main
at **ecaa61d27e7bbaea1b79d8e22120ff1843936fa7**.

The November 13 macOS concepts are the design reference. Their annotations
describe proposed changes; illustrative balances and yellow review markers
are not product requirements.

This is a macOS presentation change. Inspectors, category navigation, and
desktop column arrangements stay in Mac targets. iPhone retains its existing
detail navigation and equivalent workflows. The shared change is German
localization copy. Financial calculations, database schemas, importers and
persisted dashboard layouts remain unchanged. The new dashboard preset applies
only when creating a dashboard.

## Concept coverage

| Concept | Implementation |
| --- | --- |
| 01 Overview | Value and TTWROR together; chart height reduced to 200 points. Existing cards and chart controls retained. |
| 02 Securities | Right-hand preview removed after feedback. Full-width table retains selection, search, watchlist filters and detail navigation. |
| 03 Security detail | Chart-first design: latest quote/date/source in the chart header, historical quotes in the plot and table. Standalone quote cards removed. |
| 04 Accounts and portfolios | Full-width overview/detail navigation restored after feedback; no additional account navigator. Linked cash remains separate from securities value. |
| 05 Account groups | Members beside history, direct Edit action, existing weight column retained. |
| 06 Watchlists | Navigator widened to 250 points after feedback; divider below the member header. Existing quote progress, dates, actions and membership behavior retained. |
| 07 Performance | Chart before metrics; scope/period grouped; contributions grouped into flows, income/costs, and market movements. |
| 08 Allocation | Original classifications layout restored after feedback: distribution charts above the full-width comparison and separate rebalancing. |
| 09 Trades | Contextual inspector with entry, current/exit, shares and original transaction IDs. Results, dates, return and duration remain in the table. |
| 10 Payments | Existing controls retained. Matrix gains period selection and expandable original transactions beside it. Original amounts are explicitly distinguished from report weighting/conversion. |
| 11 Dashboards | New dashboards start with two columns of existing widgets. Direct Edit action; saved layouts remain unchanged. |
| 12 Journal | Denser filters in the existing search-first order. Single-selection details with units/counterparts. Multi-selection, export and deletion guards retained. |
| 13 Booking editor | Compact header and trailing action group. Existing settlement emphasis, inline validation, two-column form and Save & New retained. |
| 14 Investment plans | Native selection and inline due dates. Check precedes Generate; revisions invalidate the checked preview. |
| 15 Import/export | Task tiles reveal the selected form; transaction formats remain available. Backup/recovery has its own panel. |
| 16 PDF review | Files left; transactions and full details right. Review scrolls independently of confirmation. Duplicate grouping, linked entries, counts and document-stamp checks retained. |
| 17 Currencies | Visible ECB refresh, full-width rate history, and a separate converter tab. |
| 18 Settings | General, Portfolio, Providers and History navigation. Global cost-basis preference under General; base currency/rates remain portfolio-specific. Secure credentials retained. |
| 19 Portfolio chooser | Single full-width list after feedback, with Open/Locate and a row action menu. Removing an entry does not delete its database. |
| 20 Dashboard editor | Separate library/settings surface, tinted selected cards and existing strong border. Drag/drop, accessible actions, live preview and save validation retained. |

## Reusable presentation

- **WorkbenchColumns** arranges two stable child views horizontally when they
  fit and vertically when narrow, with fixed navigator and bounded inspector options.
- **TransactionInspector** presents original amounts, units and linked
  transactions using existing formatting and privacy components.

Stateful content is not duplicated across layout branches. Selection uses IDs.
Trade selection clears when its report changes because trade-row IDs belong to
that report. PDF review and plan generation retain identity/revision checks.

## Feedback revision — after manual review

- Removed the additional Accounts & Portfolios navigator and restored the
  existing full-width overview/detail flow, including detail view identity.
- Widened My Watchlists from 190 to 250 points; added long-name and narrow
  screenshot scenes for future requested capture.
- Restored the classification view and comparison column widths from the
  worktree's main-branch base.
- Replaced system-blue accents in new import tiles, settings categories,
  portfolio selection and dashboard cards with `WorkbenchStyle.accent`; the
  root now supplies both tint and accent color.
- Removed the caption above every settings category and the duplicate General
  scope subtitle. Individual setting descriptions remain available.

After the subsequent explicit build request, `python3 tools/dev.py build`
completed successfully and updated `.local/dev/Cockpit.app` with this feedback.
The existing AppModel recursion warning remains. Tests, launches and captures
were not repeated. The earlier verification and README images below describe
the preceding UI revision.
No shared behavior or iPhone workflow changed.

Feedback UI checklist:

- **Components and patterns — Verified (source review):** Existing account
  navigation and allocation views restored; palette and navigation widths
  documented in the UI guidelines.
- **Languages and values — Open:** Existing localized labels and financial
  formatters retained; English/German layout verification not run.
- **Privacy — Open:** No privacy rendering changes; runtime verification not run.
- **Content states — Open:** Existing state and mutation paths retained;
  runtime verification not run.
- **Layout and access — Open:** Source reviewed against the supplied screenshots;
  resizing, keyboard, Light/Dark and VoiceOver verification not run.

## Earlier local verification — November 13, 2026

The user explicitly requested a local macOS build, testing and README captures.
All runs used this worktree and synthetic data; no private portfolio was opened.

- `python3 tools/dev.py verify --platform macos` passed: 75 tooling tests,
  38,710 native checks (Core 1,538; IO 35,090; Persistence 810; Market 1,265;
  Authentication 7), 1 fresh-install localization check, 1,949 native view/CSV
  checks and 59 localization checks.
- After layout corrections, `python3 tools/dev.py check --views` passed again
  (1 fresh-install, 1,949 view/CSV, 59 localization checks). Later changes were
  limited to payment/allocation column widths and were compiled and captured.
- `python3 tools/dev.py build` succeeded and packaged the signed debug app at
  `.local/dev/Cockpit.app`. The final allocation/payment captures use that build.
- Nine README scenes were captured in English/German; eight selected English
  images were resized to 1360 × 900 and visually reviewed for the README.
  Additional captures cover narrow securities/settings, privacy inspectors
  and inline investment-plan review. Captures are native rendered scenes;
  they do not establish that every interaction was exercised.

Local evidence is under `work/runs/2026-11-13-macos-redesign/`: `verification.log`,
`view-checks-final.log`, `build-final.log`, and capture folders `readme/`,
`readme-corrected/`, `readme-final/`, and `allocation-final/`, with manifests.
The first sandboxed verification could not open a local OAuth listener; the
sandboxed view check could not read its temporary linked-file fixture. Both
completed successfully with the required local access. These failed attempts
are not counted as passing checks.

Visual review found and corrected an unconstrained securities directory height,
overlapping small-chart date ticks, clipped journal/PDF review columns, an
overwide payment matrix, and insufficient room for allocation adjustments.
The payment inspector now starts at the latest non-empty period. Original
amounts, existing report calculations and import mutation guards are retained.

## Interactive smoke test

The signed debug app was launched with
`python3 tools/dev.py smoke --data-directory .local/ui-redesign-smoke`. The sandboxed
launch exited before opening; the authorized launch with local access succeeded.
A new database was created inside that isolated directory using the file picker.
Importing `.local/screenshots/Cockpit-Demo.xml` reported 35 transactions.

Observed successful interactions:

- Securities list selection opens the matching quote/history inspector;
  **Open details** opens the full security, and **All securities** returns.
- Journal row selection opens the matching dividend details. Searching for
  `Bond` reduces the journal from 35 to 11 rows and clears the now-hidden
  selection and inspector. Clearing the filter restores all rows.
- Settings navigation switches from General to the portfolio-specific page,
  showing the isolated database path and existing base currency.
- The privacy toolbar toggle hides journal amounts and the selected inspector's
  amount/shares, including their accessibility text. Toggling it back restores
  the displayed values. Existing journal share-column behavior was not changed.

The smoke runner closed only its test instance after these checks. The isolated
synthetic database remains under `.local/ui-redesign-smoke/` for follow-up.

## UI checklist

- **Components and patterns — Reviewed:** Existing titles, panels, tables,
  editors and formatters reused. Adaptive columns are documented in the UI
  guidelines; platform boundaries passed.
- **Languages and values — Checked in scope:** Localization checks passed;
  English/German scenes captured and representative layouts reviewed. This is
  not an exhaustive review of all localized dialogs.
- **Privacy — Partially checked:** Inspector privacy scenes captured; masked
  journal amounts and inspector accessibility text reviewed in the running app.
  Tooltip and full VoiceOver privacy coverage remain pending.
- **States and feedback — Partially checked:** Native view/CSV checks passed;
  selected, empty and duplicate-review states captured. Selection, filtering,
  navigation and privacy toggling were exercised as listed above. Complete mutation,
  stale-document recovery and error workflows were not interactively retested.
- **Layout and accessibility — Partially checked:** Standard/narrow layouts
  captured, final README images reviewed, clipping corrected. VoiceOver,
  exhaustive keyboard navigation and dark appearance remain pending.

The iPhone app, PP oracle and release packaging were not run for this macOS-only
request. The compiler reports an existing recursion warning in
`AppShell/AppModel.swift:17`; it predates this UI work and remains unresolved.

During the interactive smoke test, AppKit also logged repeated
`Application performed a reentrant operation in its NSTableView delegate`
warnings while tables changed. The interactions completed and the app exited
with status 0, but the warning's origin was not isolated and remains a follow-up
finding; this is not a warning-free runtime result.

## Portfolio chooser follow-up

Removed the redundant right-hand detail panel. Known portfolios now occupy
the full list width, with Open (or Locate for unavailable files) and a menu
for relocating/removing the list entry. Name, path and availability remain in
the row. The removal tooltip explains that the database stays on disk.
Added the isolated `portfolio-list` screenshot scene for future capture.

UI checklist: **Components and patterns — Verified (source review)** using the
existing row actions; **Languages and values, Privacy, Content states, Layout
and access — Open**, runtime verification not run. This Mac-only presentation
change retains the existing iPhone flow. No build, test, launch or capture was
run after this follow-up; the last local app bundle predates it.

## Approved quote-chart design and directory follow-up

Implemented the approved image proposal in the Mac security detail: the two
standalone quote cards are removed; the chart header shows the separate latest
quote, date, source and Add/Edit action. WKN and status remain near the title.
Daily high, low and volume are in the chart panel. Holdings and the historical
quote table follow directly below. If no separate latest quote exists, the
header explicitly labels the newest historical quote as a fallback.

`PriceHistoryChart` accepts an optional independently annotated point. Its date
and value participate in plot bounds and pointer selection, including when
there is no historical series. The point is never added to persisted prices or
the historical line. Same-date observations remain distinct; an older separate
latest quote keeps its date and is omitted from a one-year plot if outside its
window. Invalid dates/non-finite plot values are excluded. Existing quote
formatting, price editing and public-quote visibility rules are retained.

The securities directory's right-hand preview was removed as requested during
implementation. Row selection now keeps the table full width. Double-click/
primary table action and the row menu still open the separate detail view.
Selection actions and filters are retained.

This is a Mac layout revision. The shared chart marker is optional and its
existing iPhone callers keep their current chart/header and tap workflows.
New deterministic `security-chart-*` scenes cover latest-only, history-only,
empty, same-date, older latest, narrow, dark and privacy layouts. Directory
scenes are now named `security-selection*`, reflecting the removed preview.

UI checklist for this revision:

- **Components and patterns — Verified (source review):** Existing panels,
  quote editor, selectors, provider actions and shared chart reused.
- **Languages and values — Open:** English/German copy and decimal-string
  formatting retained; runtime review not run.
- **Privacy — Open:** Existing public quote visibility and confidential note/
  holdings guards retained; runtime/accessibility checks not run.
- **Content states — Open:** Explicit latest/history fallback and empty states
  implemented, screenshot scenarios maintained; execution pending.
- **Layout and access — Open:** Adaptive header, named edit control and dated
  chart annotation implemented; window, keyboard and VoiceOver checks pending.

No build, test, launch or screenshot capture was run for this revision. The
previous local build and README images predate these changes.

## Quote period controls

Expanded the Mac security chart to 1M, 3M, YTD, Year, All Time and Custom
(German: 1 M, 3 M, Lfd. Jahr, Jahr, Gesamt, Eigener). Year is a trailing twelve
months; YTD begins on January 1 of the newest available quote's year. Presets
retain the chart's existing newest-quote anchor. Custom reveals bounded From/To
date controls with inclusive day endpoints, initially set to the last year.
Both historical points and the latest marker follow the selected range; the
header continues to identify the latest available quote. Empty ranges use the
existing chart empty state. Switching securities resets the chart window.

This requested Mac-only control revision leaves the iPhone's existing local
chart-window workflow and global reporting periods unchanged. Deterministic
scenes now include every new preset and custom dates at normal/narrow widths.

UI checklist:

- **Components and patterns — Verified (source review):** Existing segmented
  picker, date controls, adaptive header and shared chart reused.
- **Languages and values — Open:** Existing English/German translations and
  shared date calendar reused; runtime label/layout review pending.
- **Privacy — Open:** No new portfolio amounts exposed; runtime review pending.
- **Content states — Open:** Inclusive filtering, bounded dates and empty-range
  presentation implemented; manual interaction verification pending.
- **Layout and access — Open:** Accessible control names and adaptive date rows
  provided; resizing, keyboard, appearance and VoiceOver checks not run.

No tests, builds, app launches or screenshots were run for this follow-up.

## Read-only quote summary

Removed the inline Add/Edit quote button from the Mac chart header at the
user's request. Also removed the Active/Inactive badge below the security
title; an optional note retains its existing privacy guard. The stored status
and directory status column are unchanged. Quote, date and source remain visible. The security's main
Edit action and historical quote row editors remain in place. Existing
`security-chart-*` scenes cover this read-only header. iPhone is unaffected.

UI checklist: **Components and patterns — Verified (source review)**, existing
summary stack and combined accessibility label retained. **Languages and
values — Verified (source review)**, no new strings or formatting changes.
**Privacy, Content states, Layout and access — Open**, runtime checks not run.
No tests, build, app launch or screenshot capture was performed for this removal.

## Historical quotes only in the plot

Removed the separate latest-quote dot and its annotation from the Mac chart.
The latest quote, date, source and daily metadata remain in the chart panel.
The line and pointer inspection use the historical series, including a stored
historical quote for the same date if one exists. The latest-only scene shows
the summary and the empty plot state. The iPhone chart continues to use the
same shared historical chart and its existing selection workflow.

UI checklist: **Components and patterns — Verified (source review)**, shared
history plot and summary retained. **Languages and values — Verified (source
review)**, no new copy or formatting. **Privacy, Content states, Layout and
access — Open**, runtime checks not run. No new build, tests or captures.

## Security editor and detail actions

The Mac editor now puts name and currency above the identifier row, then shows
the historical and latest quote sources side by side. Provider-specific fields,
imported source choices and manual currency entry remain available. Additional
details holds the calendar, attributes, notes, status and delete action.
The existing draft validation and commit path are unchanged. The iPhone
retains its existing native editor and quote-update workflow.

Removed the quote-update action from the Mac security detail header. The
directory retains its existing update actions.

- **Components and patterns — Verified (source review):** Reused labeled fields,
  the workbench accent, privacy notice and standard keyboard shortcuts.
- **Languages and values — Verified (source review):** Added German strings and
  retained the existing formatting and validation paths.
- **Privacy, Content states, Layout and access — Open:** Added editor scenes,
  including dark mode and privacy. Runtime verification is pending.

No build, tests, app launch or screenshot capture was run for this follow-up.

## Compact booking journal filters

Use one Mac journal heading with a live result count. Place search, the
searchable scope picker, transaction type, period, reset, and export
immediately above the table. Stack the controls when space is limited.
Use one selection field style. The period field shows the applied range and
opens a bounded From/To editor; Cancel preserves the applied range, and Clear
Date Filter removes only that filter. Reset Filters clears all filters and
search. The journal still receives an inclusive day range. iPhone uses the
same selection labels with its compact filter card and native grouped menus.

- **Components and patterns — Verified (source review):** Reused search,
  the scope popover, the journal table and the export menu.
- **Languages and values — Verified (source review):** Localized labels and
  counts; reused the existing day formatter.
- **Privacy, Content states, Layout and access — Open:** Existing search
  privacy guards and empty states retained. Added wide and narrow active
  period scenes. Runtime verification is pending.

No build, tests, app launch or screenshot capture was run for this follow-up.

## Full-width exchange-rate history

Removed the Mac checkbox and split layout for showing the converter alongside
the chart. Exchange-rate history fills the page; the converter is available
in its own tab. The conversion logic, quote refresh, and CSV export are
unchanged. The iPhone already uses separate history and converter views.

UI checklist: **Components and patterns, Languages and values — Verified
(source review)**, existing tabs and panels retained and unused copy removed.
**Privacy, Content states, Layout and access — Open**; the currencies scene
includes synthetic observations for review. No build, tests, or capture run.
