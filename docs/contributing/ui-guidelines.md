# UI guidelines

Use this guide when adding or changing Cockpit’s Mac and iPhone interfaces, including windows, menus, dialogs, navigation and touch workflows. It is the shared baseline for new work. Align existing screens when changing the relevant area, and report remaining gaps. These requirements do not establish that every existing screen has been audited or already complies.

## Shared standards

| Area | Requirement and reference |
| --- | --- |
| Page structure | Reuse `PageTitle`, `ContextPageTitle`, `Panel`, and `WorkbenchStyle` for headings, spacing, and surfaces. Keep actions near the content or selection they affect. See [Design.swift](../../src/macOS/CockpitApp/DesignSystem/Design.swift) and [ContextPageTitle.swift](../../src/macOS/CockpitApp/DesignSystem/ContextPageTitle.swift). |
| Components | Reuse presentation components from [DesignSystem](../../src/macOS/CockpitApp/DesignSystem/README.md). Keep feature-specific presentation in its owning feature; promote a pattern to DesignSystem when several features need it. |
| Interaction | Keep selection, editing, saving, cancellation, and deletion consistent with the surrounding workflow. Use clear action labels, prevent invalid or duplicate submissions, and preserve entered values when validation fails. See `SheetLayout` in [Design.swift](../../src/macOS/CockpitApp/DesignSystem/Design.swift). |
| Content states | Distinguish empty results, loading, warnings, and failures. Explain what happened and provide an appropriate next action. Reuse [EmptyPanel](../../src/Shared/App/AppCharts/EmptyPanel.swift) and the platform’s warning component. |
| Language and values | Support English and German through `L10n.text`. Reuse `WorkbenchFormat` for numbers, currencies, percentages, and dates rather than introducing view-specific formatting. Preserve financial precision and external values at their boundaries. |
| Privacy | Render confidential values through `FinancialValue` and `FinancialContent`. Include charts, tooltips, and accessibility output when checking for disclosure. See [FinancialVisibility.swift](../../src/Shared/App/AppPresentation/FinancialVisibility.swift). |
| Accessibility and layout | Give controls meaningful accessible labels, keep iPhone actions reachable at large Dynamic Type sizes, provide Mac keyboard access and a usable focus order, and communicate status beyond color alone. Keep content and actions usable when resizing the window and in Light and Dark appearance. `MoreActionsMenu` in [ContextPageTitle.swift](../../src/macOS/CockpitApp/DesignSystem/ContextPageTitle.swift) shows labeled secondary actions. |

Pass new English display strings through `L10n.text` and add German translations to the app resource catalog under `src/Shared/App/AppContracts/Resources`. New installations use English. Choose English or German under **Settings → General → Language** on Mac or **More → Manage App → Settings → Language** on iPhone. The selection applies immediately across portfolio files and is saved for the next launch. Use `AppLanguage.select` to change the preference and resolve translated labels during rendering so open views can update in place. System-provided controls follow the system language. Preserve file-format tokens, incoming strings, and external-provider values at their original boundaries. Interface language alone does not change the formatting policy in `WorkbenchFormat`.

The privacy toggle masks absolute balances and amounts across windows. Relative charts can remain visible without amount axes or absolute tooltips. Editors with masked financial inputs cannot save. Exports retain the original values.

## Typography

Use [`WorkbenchStyle.pageTitleFont`](../../src/Shared/App/AppCharts/WorkbenchStyle.swift) for every page, including context menus that serve as titles, task headers and scrolling security names. The bold system styles start at 22 pt (`.title` on Mac and `.title2` on iPhone). Preserve system spacing and Dynamic Type across tabs and navigation depths. Allow long labels to wrap. Use `phoneInlineNavigationTitle` for native sheet navigation bars and the `SheetLayout` title style for Mac dialogs.

Use SwiftUI’s semantic system text styles for other roles. Use `largeTitle` for headline
values, `title` for prominent card values, `headline` for sections, and
`body`, `subheadline`, or `caption` for supporting text. Use `monospacedDigit()`
for numeric alignment.

Let iPhone text respond to Dynamic Type. In fixed navigation controls and
icon tiles, the symbols and compact tab labels can stop at the largest standard
size to fit their bounds. Keep the controls’ accessible labels and touch targets.

For a manual comparison, use `overview`, `overview-narrow`, and
`ledger-booking-new` on Mac and `overview`, `security-detail-long-name`, and
`settings` on iPhone. Use the iPhone system text-size setting to cover default
and accessibility sizes.

## Liquid Glass

Use Apple's Liquid Glass for navigation, compact contextual controls and
primary actions. Keep report panels, charts, tables and form fields on solid
surfaces. Use `cockpitGlass` for custom navigation surfaces and
`cockpitProminentButtonStyle` for emphasized actions in both targets. The
modifiers use the system glass material with an SDK and OS version of 26 or
later. The deployment targets remain macOS 14 and iOS 17, with standard
materials and bordered prominence available as fallbacks.

| Area | Where the design applies |
| --- | --- |
| Mac workbench | `RootView` uses WorkbenchSplit beneath the unified window toolbar. Use a single solid background across the detail column and group report controls separately from global search, quote status and privacy. All 15 sections and their detail views use this workbench. `PageTitle`, `ContextPageTitle`, `Panel` and `MetricCard` provide the content styling. |
| Mac toolbar and sidebar | The window toolbar provides data freshness, search, privacy and the Record Transaction plus across workbench pages and details. Show the valuation date on pages that use it. Reporting scope controls belong to their report pages. Fit the sidebar content and brand inside the split column's viewport. Use an 18-point symbol slot and single-line labels with full-name help, including the fixed footer. |
| Mac sidebar colors | Use one inset glass surface for the sidebar, with the adaptive panel color as its fallback. Use green `WorkbenchStyle.teal` symbols and primary text. Mark the current destination with semibold text and an 18-percent green rounded rectangle, including Settings in the fixed footer. `SidebarActionRow` shares this appearance across destinations and Settings. `WorkbenchSplit` clips each pane to its own viewport below the toolbar; the status bar sits below the split. Keep customization secondary. This styling is macOS-specific; iPhone retains its existing navigation pattern. Capture the overview, dark sidebar and `sidebar-plans` scenes when visual verification is requested. |
| iPhone navigation | `PhoneRootView` uses the same glass controls for the header and four-tab bar across primary pages, More destinations and pushed details. Use its safe-area bar for the floating tabs. Use its shared `navigationRow` for Back at the leading edge, the page title and trailing actions, in that order. Root tabs omit Back and start with the title. Page titles move below the controls at accessibility text sizes or when the title does not fit beside the controls. Security titles retain their fixed control positions. |
| File chooser, search and help | Use the platform page and panel components for portfolio selection, new portfolios, loading and search. Guided help keeps its contextual placement and uses shared action styling. File pickers, alerts and external sign-in use their system presentations. |
| Editors and import review | Use `SheetLayout` or the feature editor on Mac and `PhoneCard` and `PhoneAction` on iPhone. `PhoneTaskLayout` gives save and import actions a fixed footer below the scroll view and above the bottom safe area. The task header provides Cancel and replaces the tab bar for booking and import-review routes. |

On Mac the sidebar header shows the Cockpit Portfolio name and current workspace together.
The entire header opens a popover with a check beside the current workspace.
Use the shared selection rows so full workspace names fit and are keyboard
accessible, including when the sidebar is at its minimum width.
Use the sidebar's adaptive text and separator colors so labels keep their
contrast against the glass in Light and Dark appearance.
The toolbar uses the system material for global actions and the prominent
button style for Record Transaction. Use `WorkbenchBackButton` for the
return from a detail or a contextual import. Keep its label above the
glass background with adaptive foreground colors. Label the account and
portfolio detail import menu and group it with Edit and Record Transaction.
A table selection gets one material surface around its commands. Keep controls within that bar individually
accessible. Use `workbenchPagePicker()` for a native segmented page switcher
that becomes a menu when the localized choices exceed the available width.
Both presentations use the same selection binding.

Use the [workflow inventory](workflow-coverage.md) for the section and detail
routes on both platforms. The existing section scenes and the overview, menu,
booking and privacy variants provide entry points for the
[manual screenshot workflow](screenshots.md).

## Common patterns

Put **Skip quote updates** above the historical and latest providers in the
Mac and iPhone security editors. Use the platform's native toggle and keep
both providers editable. When enabled, explain the effect on online quote
retrieval and freshness warnings beside the control.

Use the [component catalog and placement audit](ui-components.md) when choosing
where to put a control or extending an existing component. The catalog lists
the owning targets, examples, and remaining differences.

- **Charts:** Use [AppCharts](../../src/Shared/App/AppCharts/README.md) on both platforms. Keep the same marks, axis formats, colors, legend and accessible values. The Mac chart inspects a point on hover and pins on click; the iPhone chart uses a tap to pin and a second tap to clear. The iPhone overview also follows a horizontal drag and keeps the last selected point when the finger lifts. Use the directional chart overlay so vertical swipes continue to scroll the page. Wrap wide heatmaps in their shared horizontal scroll and keep data available through VoiceOver.

- **Chart controls:** Use [ChartControls.swift](../../src/Shared/App/AppCharts/ChartControls.swift) on both platforms. Keep controls that affect one chart in its card header, above the plot. Put report-wide scope and periods in the page header when they drive several views. A chart that anchors a report may expose the report period once in its card header, as Overview does. Show the selected period and use the shared From/To editor with Cancel and Done. Keep settings available in loading and empty states. Give secondary chart actions a light green fill and reserve solid green for the selected chart metric and primary confirmation. Stack controls when their labels do not fit.

- **Chart profile editor:** Use the shared [profile controls](../../src/Shared/App/AppCharts/ChartProfileEditorFields.swift) and preview on Mac and iPhone. Preview the unsaved draft for the current reporting period and scope. Use the chart palette for the series list and suppress absolute previews in privacy mode. Put profile actions beside the name and series actions beside their rows. The Mac sheet keeps profile navigation at the left and supports drag ordering; both platforms offer move commands in the row menu. Keep the save and cancel controls reachable while long lists scroll.

- **Pages:** Use `PageTitle` for a fixed heading and `ContextPageTitle` when the heading also selects the current context. Use their action areas for page commands and `MoreActionsMenu` for secondary commands at the scope they affect. Use shared style values for panel insets and page spacing.
- **Currency converter:** Use the shared amount and result fields with localized currency selectors. Give both fields equal space in the full-width Mac card and stack them on iPhone or when they cannot fit side by side. Keep the exchange date in the header and the saved reference rate below the fields. Mask the amounts and rate in privacy mode.
- **Tables:** Use the existing `SortableTable`, `TableColumnSort`, and `TableSortHeader` helpers from [TableSorting.swift](../../src/Shared/App/AppCharts/TableSorting.swift) where sorting is needed. Keep selection and row actions consistent with the owning feature. Format financial columns through the shared formatters and privacy components; verify sort behavior with values hidden.
- **Performance tables:** On Mac, align the striped risk comparison and security performance tables with their panel edges. Use the holdings table pattern for symbol tiles, single-line security names that open details, and trailing numeric values. Show the full name in help for security links. On iPhone, use `PhoneRow` in a `PhoneCard` for risk comparison and expand each security performance row to show its metrics.
- **Table selection:** Put the selected count, compact commands, and an accessible Clear Selection button between the filters and table using `SelectionActionBar`. Keep commands scoped to visible selected rows. Use a check alongside the teal row fill in the securities directory, and keep macOS table keyboard and modifier-key selection. On iPhone, retain an explicit selection mode and place the same commands just above its rows.
- **Dialogs:** Use `SheetLayout` for the shared title, validation message, content, and action footer where it fits the workflow. Keep Cancel and the primary action in that footer, with Escape and Return behavior provided by the shared layout. Reuse the existing [editor host](../../src/macOS/CockpitApp/DesignSystem/NativeEditor.swift) for supported entity editors; new features follow the boundaries in [Add a feature](development.md#add-a-feature).

- **Portfolio saves:** Use the shared [document session](../../src/Shared/App/AppSession/README.md) to commit changes in the background. The workbench status on Mac and the status below the header on iPhone report the write phase. Disable another submission while saving and retain the draft on failure. Show the committed value after SQLite confirms the write.

Before implementation, identify the applicable patterns and the expected user-visible outcome. If a new shared pattern is needed, add its rule and reference component here in the same change. Describe necessary deviations and unresolved requirements in the change report or PR description. Open baseline work is to audit existing screens against these standards; record concrete gaps as they are found without claiming coverage of untouched screens.

- **Transaction entry:** Use DesignSystem's `BookingEditorLayout`, `BookingCard`, and `BookingField` for a compact cash sheet and a wider trade sheet with details and settlement side by side. Put the optional time beside the date and the note below the main fields. Keep validation and the Cancel/Save footer visible while scrolling. `Save & New` is available for new entries and advances the draft's document stamp only after a successful commit. Preserve existing statement amounts unless the user enables calculation from price. Use `FinancialValue` for summaries and suppress all inputs while privacy mode is active.
- **Numeric fields on iPhone:** Use `PhoneField` with its inline Done action in forms where the decimal keypad can cover the next field or action. Done dismisses the keypad and keeps the draft open.
- **Investment plan editor:** On Mac, reuse the transaction editor's sheet, cards, and fields. Put the plan name, transaction type, and destinations on the left, with the start, interval, and amounts on the right. Keep the note and automatic generation below the cards and Cancel/Save in the fixed footer. On iPhone, keep the existing vertically grouped task form so the same fields and actions fit a touch screen.
- **Classification editor:** On Mac, use the native [category list](../../src/macOS/CockpitApp/Features/Allocation/Views/TaxonomyCategoryList.swift) so a drag can start anywhere on a movable row. Use native insertion feedback for row edges and highlight the row for nesting. Provide the shared [move actions](../../src/Shared/App/AppPresentation/Allocation/TaxonomyCategoryMoveActions.swift) on both platforms. While saving, keep the draft mounted, show indeterminate progress, and disable competing editor actions. Preserve the draft when saving fails so the user can correct it or retry.
- **Classification levels and coverage:** Keep the Create Main Category action available regardless of selection. Create subcategories under the selected main category or branch. On iPhone, offer a Done action beside the focused weight field to dismiss the numeric keyboard. In the current distribution, show a disclosure for unassigned positions with each position's unassigned share and its value in the report currency. Keep the disclosure behind the financial privacy gate.
- **Searchable selection:** On Mac use [SelectionPopover](../../src/macOS/CockpitApp/DesignSystem/SelectionPopover.swift) and its rows for journal scope, reporting scope and assignment selection. Keep full names and disambiguation in the popover. Single choices apply immediately and show a check; multi-selection shows checkboxes, a count and an explicit confirmation. Keep the owning feature's options, eligibility and selection behavior.

- **Guided help:** Keep the real workbench mounted and interactive. Use compact contextual cards close to their targets, with short copy and one primary action. Anchor to the actual control, keep it uncovered, and clamp the card to the viewport. Reserve centered cards for the welcome and finish. Use DesignSystem's `guidanceTarget(_:)` with the `guidanceTarget` environment value for layout-neutral highlights; highlights never intercept pointer or accessibility events. Explain the target in text as well as color. Without an open file, show genuine empty states and disable document actions; never generate portfolio data for a tour. File dialogs use their usual confirmation and cancellation behavior. On iPhone, use `phoneTourTarget(_:)` on the live page to position `PhoneOnboarding` relative to the highlighted control. Keep the tour in the navigation path while a child page is open so Back resumes the same step.

- **Linked portfolio files:** Keep opening a linked file distinct from importing a backup. Show when saving is in progress, when the file has been written, and when edits stay on the device. Use the existing Mac status bar and the iPhone Portfolio section in Settings. Offer retry on failure and give the recovery entry a clear name in Recent portfolios.

- **Opening a portfolio:** Read SQLite in the background. While it loads, show an indeterminate progress indicator and “Opening portfolio…” without exposing the file path. Keep the current screen mounted and prevent duplicate opens. On success show the new portfolio; on failure return to the previous screen with an error.

### macOS workbenches

Put the workspace selector beside the Cockpit brand. Keep combined net worth
and the securities workbench reachable from the property workspace. Use the
same sidebar selection, panel, metric and form patterns for property records.
Keep confirmed holding values separate from forecasts. Use FinancialContent
for property charts and workbook cells and FinancialValue for row amounts.
Keep reference dates and reporting currency visible on combined reports.
Publish the current balances and asset breakdown when their valuation is ready.
Show pending or unavailable history and classification in their own panels.

Use the journal filter panel and sortable native table for property records.
Keep the property journal payment summary on the same filtered payment set
as the table and provide a link to the Cash flow report for the trend.
Use the shared chart pointer interaction for amounts and dates. Keep the
workbook forecast, confirmed drawdowns and confirmed loan balances
identifiable in labels and chart legends. Use the shared booking sheet
with separate booking details and settlement amounts.

In the Mac financing report, use three metrics for commitments, confirmed
debt and remaining credit. Label a partial debt total as a subtotal and show
known loan lines through data gaps. Place the balance history and annual loan
forecast in equal `WorkbenchColumns`. Below the charts, show full-width
contract rows with the commitment, recorded draws, unused credit and confirmed
balance. Use a disclosure for the terms, interest, and contract actions. Offer
direct disbursements from the loan. In the editor, distinguish tracking from
the first disbursement from taking over an existing balance. Keep the statement
editor available for dated reconciliation and missing opening balances.

In the Mac construction report, list installments by milestone date with the
planned amount, open amount, and payment status in aligned columns. Expand one
milestone at a time for purchase payments and linked loan disbursements. Use
separate progress indicators and booking actions. Stack the details on narrow
windows and keep dates and milestone names visible in privacy mode.
Use square fills for the column header and selected milestone row inside the
rounded outer panel. In Loans, Construction, and Valuations, use the journal's
compact prominent button for the page-level record action. Show a choice only
when the record type or property still needs to be selected.
In the monthly funding report, show the chart on the left and the figures on
the right. Share the selected month with the booking details. Distinguish
scheduled purchase installments, closing costs, and draws from booked cash
movements. Stack the table below the chart on narrow windows. Put the annual
interest comparison and its individual entries beside the cumulative draws.

Keep the property directory, filters and row actions usable while current
amounts load. Load its history independently. Keep an object detail and
planning controls available while its forecast or editor preview updates.

When the main window first becomes active on launch, size it to the usable
area of its display. Keep the standard window controls and allow manual
resizing and full screen during the session.

Clip shared `Panel` content to its rounded outline before drawing the border.
Native table backgrounds should end at that outline when a table fills the panel.
In the sidebar, place the brand directly above the scrollable navigation in the
column layout. Use a separate resize handle on the divider. Size both workbench
panes from the available window viewport so the sidebar divider meets the title
bar separator and long pages cannot move the top edge of either pane.
Use the petrol fill and bold label for a clicked sidebar selection. Keep a
separate petrol focus outline when navigating by keyboard.
On Mac, use the same navigation and sidebar editor for Combined overview,
Securities & accounts, and Real estate. Keep Settings and Customize Sidebar
in the fixed footer. Save the order, visibility, groups, and width per
workspace. Open portfolios on Combined overview and keep the workspace
switcher available when individual entries are hidden.

Use WorkbenchColumns for a table with an inspector or a navigator with detail
content. Supply exactly two children, wrapping multiple views in a stack. Set
the minimum primary width from the table columns and use a fixed primary
width only for navigation. For two peer reports, use the equal-width option.
Narrow windows stack the same child views, keeping
editor state and tasks alive. Bound scrolling inspectors so long content does
not hide the table or confirmation actions.
In the Mac account group report, align the chart and members panels to the
same height when side by side. Keep each panel's natural height when stacked.

The securities directory stays full width when selecting rows; open the separate
security detail through the row menu or primary table action. In the Mac security
detail, lead the history chart header with the latest quote, date and source;
retain the chart's accessible name. Plot only historical quotes; the separate
latest quote stays in the summary. If no separate latest quote exists, label the
fallback as the last historical quote.
Keep daily quote metadata in the same chart panel and retain the historical table.
Keep the quote summary read-only, without an inline Add/Edit button.
Keep manual quote updates in the securities directory. The Mac security detail
header offers booking, investment plan and edit actions. In the editor, group
editable identity fields under Security Details and show the two quote sources
side by side. Reveal provider-specific settings when applicable and keep the
remaining metadata under Additional details. Keep Cancel and Save visible when
long forms scroll, and use the workbench accent for Save.
The Mac quote chart offers one month, three months, year to date, trailing year,
all history and custom dates. Anchor presets to the newest available quote;
year to date begins on January 1. Custom From/To dates include both endpoints
and filter the historical series. Keep this selection
local to the chart, independent of report dates and holdings.

On Mac, keep the reporting scope at the right of the page heading in
Performance, Allocation, Trades, Payments and Dashboards. In Performance, put
the period in each tab's chart or table header. Use a single trailing row in
the return chart for the active profile, Chart Profiles and the period. Stack
within the card at narrower widths and on iPhone. For Payments, keep the
shared period with the controls below the title so it stays available in
the chart, matrix, calendar and transaction views.

In dashboard editing, put the shared chart profile manager in the return or
asset chart widget's settings. Explain that its Save action affects other
charts using the profile. Let users choose the widget's profile separately
and keep the dashboard draft when the manager closes.
Use a separate inspector panel on Mac. Show the selected widget's name and
column, and group chart settings into General, Chart Profile, and Appearance.
Allow long labels and selected values to wrap. Keep widget removal in the
footer, outside the scrollable settings. Use the same field groups on iPhone
and confirm removal from the widget sheet before changing the dashboard draft.

Put the account balance, valuation date, and balance history in one card.
Use a step line for daily balances, holding each value until the next day
with a change. Make Record Transaction the primary action on the accounts and
portfolios overview and in active account and portfolio details. Preselect the
current owner on detail pages. Give Edit Details a visible text label and keep
CSV and PDF imports in the secondary menu. Offer Add Portfolio in the portfolios
section. Show the four newest journal entries below the balances and in each
detail, with owner names in the overview. Place Open All Transactions with the
preview and open the journal in the same scope. Use the existing transaction
inspector on Mac and transaction detail on iPhone when a preview row is opened.

Show a journal inspector only for one visible selected transaction. Use
`TransactionInspector` for original amounts and linked counterparts. Give it
a separate panel beside the journal table when there is room, using the same
[`InspectorPanel`](../../src/macOS/CockpitApp/DesignSystem/InspectorPanel.swift),
summary strip, and detail rows as Trades. Show the security or owner and
booking type first. Group amount and shares where applicable, and keep linked
transactions separate from the selected entry. Let details scroll independently
of Edit. Read-only report previews can keep their existing outer scroll container.
Keep bulk actions and CSV export attached to the visible selection; never infer
linkage from dates or amounts. Reports link their original transaction IDs and explain
when those amounts differ from weighted/converted report totals.

Keep the Mac Trades table focused on security, portfolio, status, start,
result, and return. Use the shared securities table selection marker. Show
direction, holding period, and closing date in the inspector. Keep original
transactions separate from the calculated results; open a booking in the
shared read-only transaction inspector. The iPhone trade detail uses the
same grouping and links to its standard transaction detail screen.

In the Mac journal, use `PageTitle` with a subtitle and put the visible
count in its accessory next to the title. Put scope, transaction type,
period, search, and the labeled Export menu in one row when there is room.
Let search fill the remaining width. At smaller widths,
wrap search and export below the filter fields and keep selection actions
below the toolbar. Offer Reset Filters next to Export when a filter or search
is active. Use a labeled Actions column with visible ellipsis menus for the
journal rows. Use a solid `MoreActionsMenu` button for booking rows so its
symbol stays readable on the table background in Light and Dark appearance.
Show the applied custom date range on the period field. The popover applies
both dates together and can clear just the date filter.
On iPhone, use the compact navigation header with the portfolio name, a
dedicated search row and compact filter controls to fit the touch layout.
Apply the shared From/To sheet range after confirmation,
show it in the period field, and offer a date-only reset in its menu.

Import task selection reveals one form. Keep backups separate from imports.
On Mac, File → Import → Transactions opens the shared transaction import form
in a sheet. Review the preview before confirming import.
On Mac, align the four equal-width task tiles with the panels below. Use four
columns when they fit and two or one at smaller widths. On iPhone, keep the
existing touch navigation for the same import, export, and backup workflows.
In PDF review, distinguish included files, the inspected transaction, and
duplicate inclusion. Keep the applied count and revision guards at confirmation.
Use the existing petrol `WorkbenchStyle.accent` for custom selection fills and
borders, consistent with the workbench control tint. Set the Mac root accent as
well as its tint so controls using the accent environment share the same palette.
Settings places its category picker under the page title and the selected
category's panels directly below it. Keep scope explanations in individual
controls when needed.
The portfolio file chooser uses a single list with Open/Locate and secondary
actions on each row, without a separate detail panel.
Accounts and portfolios use full-width overview/detail navigation without a
second account navigator. Watchlist navigation reserves 250 points for names
and counts in wide windows. Below 810 points of panel width, put the list
picker in the member table header. Use the same selection across window sizes.
The `watchlist-narrow` and `watchlist-narrow-dark` scenes cover this layout.

In the watchlist editor on both platforms, count visible selections before
applying search. Report hidden assignments separately and retain them on save.
Show existing members first and keep rows in place while editing. For Mac
sheets with a scrolling list, use `SheetLayout` with `usesForm: false` so
the list owns scrolling and the search field stays above it. The
`watchlist-edit` scene covers the editor on both platforms.

Classification charts retain their original arrangement above the
full-width actual/target comparison.

The [macOS redesign report](macos-workbench-redesign.md) maps the concepts to
the implementation and records pending manual UI verification.

## iPhone patterns

Use `PhoneDialogAction` with `PhoneSheetHeader` for custom sheets and
`PhoneDialogToolbar` for native navigation bars. Place Cancel on the left
when dismissing without selecting or saving. Place Done on the right when
closing a sheet whose changes already apply. Task headers reuse the Cancel
button before the title and keep Save or Import in the fixed footer.
Use `DialogActionButtonStyle` for compact iPhone dialog actions, including
chart sheets. Cancel uses primary text on neutral glass. Confirmations use
white text on `WorkbenchStyle.accent` in both appearances. Hide the native
toolbar background behind these capsules on iOS 26 and later.
Move long titles below the controls when space is limited or accessibility
text sizes are active. Keyboard Done still dismisses only the keyboard.

Keep Overview, Performance, Securities and More in the bottom navigation.
Fade scrolling content into the canvas under the glass tab bar to keep its
labels readable.
Keep tab captions close to their icons and preserve full button hit targets.
Show portfolio writes in the compact banner below the iPhone header and in the
Mac status bar. Leave the current view available during a write. The progress
indicator is indeterminate and follows the local save and linked-file write.
Use `PhoneControlMetrics` across routed pages and task layouts for compact
vertical spacing. Custom buttons, tabs and switchers use a 44-point minimum
touch target with a typical 36-point visual surface at standard text sizes.
Let labels grow or stack as needed for longer text and Dynamic Type. Use
`phoneControlRow` for native controls inside cards to avoid extra vertical
padding around pickers, toggles and action rows. Keep system dialogs and
pickers in their native presentations.
Put Transactions in the Portfolio group under More. Put the screen title
at the leading edge of the header. Place Search, privacy and the Record
Transaction plus at the trailing edge of portfolio navigation headers, in
that order. Use the task header for the booking editor. Use compact rows
with a title, secondary context and at most one trailing figure, then open a
dedicated detail page. Group edit fields vertically and keep their validation
state when a commit fails.
Dismiss the keyboard before changing the active screen. In the iPhone entity
and quote editors, end text input without animation before starting the save
so a quick commit can safely remove the editor.
Show file destinations before asking for files, then preview and commit
separately. Use `PhoneCard`, `PhoneRow` and `PhoneAction` for these patterns,
and the same `FinancialValue` and `FinancialContent` as on Mac.

Use the shared `WorkbenchStyle` palette, `PhoneCard` for the bordered surface,
and `PhonePanelHeading` to keep the title with the card it describes. Use
`PhoneSegmentedControl` to switch related views, with a petrol fill and an
accessible selected state. Stack the options when the labels do not fit or
when accessibility text sizes are active.

In Overview, put Report settings at the end of the period menu. In Performance,
put scope selection in Report settings and show any active narrower scope below
the chart heading. Put the period inside the Performance chart card next to the
profile selector and the chart profile button. Let the controls wrap at narrow
widths. Group both return metrics in one card below the chart. Keep the legend
compact and announce full series names in VoiceOver.
Reveal the inspection values when a point is selected.
In Dashboards, put the Report settings gear next to the dashboard selector.
In Payments, put payment type, period and the Report settings gear in one row
above the view switcher. In Trades, put Report settings in the period menu.
Use the shared Report settings sheet for scope selection on these three pages
and show the name of an active narrower scope beneath the controls. Use compact
glass controls with visible selections. In Payments, put total and grouping
inside the chart card and reveal inspection values on selection.
In Allocation, put the classification selector in the distribution card header
and keep Actual and Target with the chart. Place classification editing and
category assignments together below the chart. Put market value sorting beside
the market distribution title. Keep the chart area visible while loading.
In Report settings, align field names with their current values in solid cards,
stack them at accessibility sizes, and use the prominent action for Recalculate.
On the position detail, lead with the security name and valuation date,
then market value and gain. Group shares, quote and cost basis in a separate
card with compact rows.

Use `PhoneSelectionMenu` for long selections such as a benchmark security:
let the selected name wrap at large text sizes and announce it as the
control's accessibility value. Set `showsTitle` when the field name must
remain visible in a compact booking row. Align the selected name and chevron
at the trailing edge in the adaptive phone accent. Fade only the end of a
name that exceeds the available width. Keep its menu and accessibility value complete.
Use the brighter phone accent on dark surfaces for selected navigation and icon labels.
Use `PhoneScopeMenu` for grouped journal and reporting scopes. Keep the
account, portfolio and group choices in the same order and mark the current
choice with a check.

Keep the iPhone overview focused on the entire portfolio. Use the shared
abbreviated period menu with the full period available to accessibility and
remember the last period. Pair the period and settings shortcut in one glass
surface beside the Portfolio Value / Return switch. Wrap the controls when
they need more room. Reveal chart inspection values on tap or drag.
Rank the overview's visible holdings by market value in a
common currency at the report date. Put positions that cannot be valued
or converted last. Use alphabetical order while financial values are hidden.
Keep Language and Data freshness under More → Manage App → Settings. Put
Switch portfolio and Import & Export directly in Manage App. Reopen the most
recently opened file at launch and leave the chooser available if it cannot be
opened.

Keep the iPhone securities directory focused on securities in the portfolio.
Use its search field for local records, and offer online discovery as a
separate action alongside manual entry. Use the shared provider defaults,
validate the query, show possible duplicates, and open an editable draft
before adding a result.
Prepare directory rows off the main thread and render them as needed while
scrolling. Keep provider credentials in Quotes & providers in Settings.
Put the price chart first on a security detail, followed by compact,
expandable holdings rows with portfolio, quantity and value. Put booking and
investment plan actions at the end of the scrollable content. The header shows
only the name on one line. If it overflows, move the text slowly back and
forth without moving the controls. With Reduce Motion on, keep it static and
truncated. Announce the full name to VoiceOver in either mode. The chart's own
time window leaves the report date and holdings unchanged. Keep the selected
date and quote above the plot and hide financial values in privacy mode.

Put manual security quote refresh under More → Settings → Quotes & providers.
Allow the entire active portfolio, a watchlist or one security as the scope.
Offer only compatible update modes, show progress with Cancel, and keep
provider warnings available. Keep quote file imports under Import & Export.
Put Portfolio Performance ID under Connected accounts in Settings.
In `PhoneQuoteSourceForm`, group the historical and latest sources separately.
Reveal settings only when they apply to the selected provider and validate
both forms with the shared `SecurityQuoteDraft`.

On Dashboards, pair dashboard selection with a labeled actions menu for editing
and adding dashboards. Keep the add action visible when the portfolio has no
dashboards.
For dashboard layouts, use labeled move actions in the column and widget menus
on iPhone. Display columns in order down the page. Use the shared widget
settings and chart profile fields in the platform editor. Preview the selected
widget using the live dashboard renderer. Keep Cancel
in the task header and pin Save with `PhoneTaskLayout` so both remain reachable
as the layout scrolls. Save the
whole draft at once. Limit newly added columns to eight and preserve imported
layouts with more columns.

Put the shared report scope and settings shortcut at the top of the iPhone
report. Use a single full-width `PhoneGlassControlPair` with separate scope
and settings buttons on Dashboards, Trades, Payments and Allocation. Open the
scope in a searchable sheet with grouped options and a trailing selection
checkmark. Keep the period with the content it controls and available while
the report is loading or has no data. For account balance history, keep period
selection inside the balance card and keep the account's own reporting scope.
Use the same searchable `PhoneScopeMenu` for reports and bookings, with grouped
options and a distinct all-items choice. The home overview and its holdings
always use the entire portfolio; reports retain the selected scope.

On Trades, keep status and period above search. Open result and sorting
choices from the Filters sheet, with the current values visible and a Done
action to return to the updated positions.

Account and securities account details use their own report scope. Opening a
detail must not change the main overview’s scope. Show the linked cash account
separately from securities value, and open the transaction journal with the
current account, portfolio or group selected. On iPhone, use an expandable row
for position metrics and a separate action to open the security.

For bulk actions on iPhone, enter selection mode explicitly. Mark selected
rows visually and through accessibility, show the count and a dedicated Clear
selection button next to the actions in `PhoneBulkSelectionBar`, and limit the
actions to the displayed selection. In the iPhone journal, offer
export only for an explicit selection. Show the affected row count and any
linked entries before deletion. Keep financial search fields, sorting and
exports from exposing values while privacy is on.

Use `PhoneSearchField` for a single search row and `PhoneCompactLabel` for
short actions next to the content they control. Keep a text label for
ambiguous actions and an accessibility label for every icon control. Stack
control groups at accessibility text sizes and place row values below the
description so long names can use the available width. In the journal, keep
the scope visible, collapse the other filters, group entries by month only when
sorting by date, and show the journal actions menu only with selected rows.
On the journal, put scope, filters and the entry to selection mode in one row
when they fit. Wrap the controls for narrow widths and long scope names.
On Securities → Holdings, place search and a sliders button in the same row.
Keep sorting and report settings in that menu, and show the valuation date
and scope below it. Reports place the chart before links to related analyses;
reuse the existing chart, axes, legend and tap selection.

Show the valuation date in market data reports. Distinguish the observation
date from the expected date and from the last retrieval time. For index
currency corrections, show the proposed quote changes before confirming,
validate against the portfolio revision and save a backup before applying.

On iPhone, lead the transaction detail with type, amount and date. Group the
owner, security, units and linked transaction below. Make Edit the primary
action; keep Duplicate and Delete as secondary actions. Use the shared
`BookingCopyDraft` to open a new, editable cash booking with the original values. Preview both directions and their net amounts before reversing a
delivery; the shared session checks the captured revision at confirmation.

Use `PhoneTaskLayout` for transaction editing and import review. Put Cancel
in the header and keep the primary action above the bottom safe area while
the fields and preview rows scroll. Hide tab navigation during the task.

```mermaid
flowchart LR
    subgraph Mac["macOS sheet"]
        direction TB
        MacForm["Editable fields and inline validation"] --> MacActions["Cancel and Save in the sheet"]
    end
    subgraph Phone["iPhone task"]
        direction TB
        PhoneCancel["Cancel in the header"] ~~~ PhoneForm["Scrollable fields and inline validation"]
        PhoneForm ~~~ PhoneSave["Save above the bottom safe area"]
    end
```

Keep required or type-specific fields visible; put optional time and notes
under Additional details. In an import review, show the destinations and
the count of transactions the primary action will apply. Preserve privacy,
duplicate and revision checks when moving the controls.

Use the system Files browser for iPhone backups, including iCloud Drive and
On My iPhone. Import an independent copy and validate it before opening or
previewing a restore. Show a progress screen while opening or reading a
portfolio file in the background. For exports, prepare the snapshot before
presenting the system picker. Show the saved filename only after the picker confirms the export.
Allow cancellation without changing the open portfolio. Give opening an
independent backup and restoring into the current portfolio separate actions.
Review the name and record counts before applying an in-place restore.

On iPhone, check touch targets, scrolling and keyboard dismissal, and exercise
VoiceOver and larger text in addition to the applicable items below. Capture
iPhone scenes separately from Mac scenes; a macOS render at iPhone width does
not verify iOS controls or interactions.

## Loading reports and charts

Mount the card, title and controls before computing the report. Use
[`ChartLoadingPlaceholder`](../../src/Shared/App/AppCharts/ChartLoadingPlaceholder.swift)
with the same plot height as the loaded chart. Reserve the usual detail strip
and legend where the chart has them. For a circular chart, use a neutral ring;
for a table or metric, reserve rows or value slots with neutral bars. Never
show a fabricated curve, date tick or zero as a placeholder.

Keep a visible loading caption within a chart when it helps. Classification
comparison uses quiet ring and table placeholders without a page-level caption;
VoiceOver can still identify the state. Empty and failed reports use their
own messages after the request completes.

In the Mac real estate workbench, keep the heading and scope controls
mounted above the pending chart. Use the time-chart plot height for the
grid, axis, legend, and detail placeholders. For floor area and financing by
property, reserve neutral label, bar, and value slots without encoding
proportions. For asset composition, reserve the allocation ring and table.
Leave completed sections of the current
request visible while their independent calculations finish. Give pending
tables their actual headers and keep available draft inputs visible beside
their pending previews. Financial privacy takes precedence over chart loading.

Show placeholders only while the current report request is pending. Keep known
labels and controls available and replace only unresolved values. Use
`LoadingValueLabel` for individual values, `ReportTableLoading` for Mac tables,
and `PhoneLoadingRows` for iPhone lists. Reserve a few neutral rows when the
result count is unknown. Use `PaymentCalendarGrid.loading` for the payment
calendar. Keep placeholder cells out of the focus order and announce loading
through the surrounding section or value. File operations and downloads keep
their own progress indicators.

On Mac, keep global actions at the trailing edge of the native window toolbar
and the sidebar button in the leading group beside the window controls,
regardless of the sidebar's visibility. Keep the workbench split below the
native title bar. In dashboard editing, pin the page actions, canvas controls,
inspector tabs, library filters and footer outside their scroll areas. Supply
the remaining height to the scrollable panes. Narrow windows retain a readable
inspector and let the widget canvas scroll horizontally.
These window chrome rules are specific to Mac; iPhone keeps its existing
navigation and widget settings.

For a workbook review, use `BookingEditorLayout` with source and destination
cards, a batch action for repeated source choices, and optional row-level
overrides. Show the effect of an update next to its review controls. Keep
original workbook values and imported planning records available from the
property and render financial previews behind the privacy gate. Show the
financial source beside the relevant forecast value or in the chart detail.
Place the action for a missing source on the owning forecast row. Report
plan changes and import metadata separately in the preview.

In the combined wealth overview, share one report date across balances and
components. Put the chart mode and period in the wealth trend header.
Show net worth as an area chart and mark changes on dates with confirmed
construction debt records. The asset-type mode aligns the securities and
accounts and property contribution plots on a shared date axis with
separate currency scales. Keep missing values as gaps and retain the selected
date span. Label outstanding debt separately from gross assets, offer a
direct route to each underlying workbench, and link named valuation gaps
to the relevant editor on the reported date.

Use the allocation ring layout and green palette for the combined asset
composition. Center the total in the ring and place the legend to its right
when it fits. Stack the legend below the ring at narrower widths. Match slice
and row colors and share their hover and pinned selection. Align amounts and
shares and keep zero-valued categories in the legend. Each top-level category
includes its subcategories and can expand to show them. Show known amounts
when missing or unreconciled totals prevent displaying the ring and shares.
Explain the share basis when balances are negative. This combined overview
belongs to the Mac real estate workbench.

For a property going into holdings, keep the confirmed records and the
financial preview in one sheet and commit the transition as one undo step.

For a construction installment, put one payment action on the milestone.
Use the existing booking sheet with payment and financing fields beside the
prospective installment and loan balances. Save a direct bank payment and
its draw in one revision. Keep recorded drawdowns selectable for attribution
to the installment. In the expanded milestone, show the confirmed share as
a teal progress bar and show the amounts with and without an attributed
drawdown. Hide the bar and its percentage in privacy mode.

For monthly construction funding, put the chart and table behind a segmented
picker in the same panel header. Open on the chart and keep the selected
month, summary, and booking actions across both tabs.

Show cumulative construction drawdowns across the workbench width with
construction interest below. Use a dashed, labeled reference line for the
purchase price and mask it with the chart in privacy mode.

## UI change checklist

Copy these five items into the change report or PR description for a UI change. Mark each **Verified**, **Not applicable**, or **Open**, with a short explanation. For verified items, state what was actually checked; for open items, describe the limitation and follow-up.

The checklist does not authorize tests, builds, app launches, or screenshot
capture. Apply the [manual execution policy](development.md#manual-execution-policy).
When execution was not requested, mark runtime-dependent items **Open — not
run; manual verification pending**. They do not block implementation handoff
or PR creation.

- **Components and patterns:** Existing shared components and page, table, and dialog patterns used; new shared patterns documented.
- **Languages and values:** English and German checked, including longer labels and shared financial/date formatting where applicable.
- **Privacy:** Visible and hidden values checked in the affected views, charts, tooltips, accessibility output, and editors where applicable.
- **Content states:** Relevant empty, loading, validation, warning, and failure states checked.
- **Layout and access:** Affected workflows checked in both running apps. Check resizing, keyboard navigation and focus on Mac; check touch, small widths and Dynamic Type on iPhone. Check Light/Dark and accessible labels on both. Record the sizes, device and interactions exercised.

When explicitly requested, run the relevant [verification checks](verification.md#check-layers), build the app, or exercise the affected workflow visibly in an isolated portfolio, within the requested scope. Headless view checks establish app and presentation logic; they do not establish window layout, focus, keyboard, or VoiceOver behavior. Maintain the scenes for changed views; use the [screenshot scene workflow](screenshots.md#local-screenshot-scenes) when capture is requested and synthetic data for public images. Screenshots document the captured layout; record interactive checks separately.

### Mac property management

Use the existing workbench, charts, and booking editors. Keep the acquisition
editor in property details. Use the construction and financing pages for
installments, draws, loan terms, and recorded balances. Keep confirmed
property payments in the journal and the cash-flow view. Show payment links
and provide a repair action when an account transaction is unavailable.
Open the property journal booking sheet directly from the page action.
Choose the booking type and property in the sheet and show fields for that
type. Keep the payment amount in the footer and secondary fields in a
disclosure. Show the property and account assignment as secondary text in
the booking and assignment columns. Offer a filter and a direct repair
action for outdated account links.
Place the property selector next to the search on Valuations. On the other
report pages, show the active property in the subtitle and clear its scope
with Reset filters. Show the reporting date in the window toolbar and
include relevant dates in reports.
Group holdings and construction in the directory. Show the valuation date
with the market value and keep construction debt separate from holdings
equity. Distinguish unit use from maintenance status.
Separate occupancy in holdings from planned units. Show the segmented bar
when holdings span multiple uses. Keep the summaries scoped to the property
selection and apply the search and status filters to the lists. Order open
maintenance by due date ahead of completed work and flag overdue records.
Show the known open budget separately from linked recorded expenses.
Use one sheet to add or edit a unit, with details, availability and use, and
an optional note. Show the unit's effective use at the reporting date. Derive
rented use from the active lease and offer manual use without one. Show
previously recorded floor information as part of the unit label.
Put loan search in the contract table. Compare recorded drawdowns with the
commitment in each row, and show the available amount beside the bar. Hide
the bars when draw history is incomplete or privacy mode is enabled. Keep
terms, recorded balance history, and activity together for the selected
contract. Show a step chart when observed balances change, with gaps for
unknown values. Report a single balance or an unchanged history as text.
Choose the loan record type inside the booking sheet. Group assignment and
amounts, and preview the effect on credit or balance from the recorded
ledger. Keep forecast terms, sources, and notes available on demand.
Use a selected row to open installment details. Keep the selected
month in sync across the construction chart, table, and details. Distinguish
open loan terms from a known zero in the debt chart. Use the selected
cash-flow period for the summary, property rows, and bookings. Label
holdings and construction balances separately. Show income above zero,
operating and financing costs stacked below zero, and a diamond for net
cash flow. Distinguish periods with zero net flow, no operating bookings,
and unavailable values. Show the result after reserves when the period
contains reserve movements. Keep the operating and complete journal in the
bookings tab. Limit booking searches to that list. Change the payment type
inside the shared sheet and preview the portfolio-currency cash flow for
the affected period using the recorded-payment rules. Keep recorded
valuations distinct from the market value
of holdings, and reserve trend charts for comparable valuations.
Use the reporting date and the same panel surface for both valuation
summary cards. Apply the history period and search to the recorded entries.
Show full market values and their sources in the history. The row's Edit
action opens the booking sheet directly. Keep the date, status, name, source,
market value and note visible together. Show the ownership share from the
property below the market value.
Keep Save and Cancel in the footer and confirm removal in that same footer.
Mask financial values, chart details, and sorting in privacy mode. Use the
shared booking sheet footer and save linked records in one portfolio
revision.
