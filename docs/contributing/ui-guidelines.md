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

Pass new English display strings through `L10n.text` and add German translations to the app resource catalog under `src/Shared/App/AppContracts/Resources`. New installations use English. Choose English or German under **Settings → General → Language**, then relaunch to apply the setting. The language setting applies across portfolio files. Preserve file-format tokens, incoming strings, and external-provider values at their original boundaries. Interface language alone does not change the formatting policy in `WorkbenchFormat`.

The privacy toggle masks absolute balances and amounts across windows. Relative charts can remain visible without amount axes or absolute tooltips. Editors with masked financial inputs cannot save. Exports retain the original values.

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
| Mac workbench | `RootView` uses the native split-view sidebar and unified window toolbar. Use a single solid background across the detail column and group report controls separately from global search, quote status and privacy. All 15 sections and their detail views use this workbench. `PageTitle`, `ContextPageTitle`, `Panel` and `MetricCard` provide the content styling. |
| Mac overview toolbar and sidebar | The overview toolbar provides data freshness, search, privacy, valuation date and transaction entry. Reporting scope controls belong to their report pages. Fit the sidebar content and brand inside the split column's viewport. Use an 18-point symbol slot and single-line labels with full-name help, including the fixed footer. |
| Mac sidebar colors | Use the adaptive panel surface, green `WorkbenchStyle.teal` symbols and primary text. Mark the current destination with semibold text and an 18-percent green rounded rectangle, including Settings in the fixed footer. `SidebarSelectionAppearance` suppresses only the native selection paint so the List retains native selection, section disclosures, keyboard handling and accessibility. Keep customization secondary. This styling is macOS-specific; iPhone retains its existing navigation pattern. Capture the overview, dark sidebar and `sidebar-plans` scenes when visual verification is requested. |
| Mac window dividers | Keep the status bar below `NavigationSplitView` in the workbench stack so it reserves actual window height for the sidebar footer. Let the column backgrounds continue into the toolbar with `.toolbarBackground(.hidden, for: .windowToolbar)`; AppKit's tracking-separator background otherwise extends past a thin split divider. Clip the detail content before applying its background so scrolled content cannot paint over toolbar controls. `SidebarSplitWidth` keeps the thin native divider and its toolbar tracking item attached to the same split view after toolbar updates. Size sidebar content flexibly inside the column and clip horizontal overflow without fixing its height from a `GeometryReader`. Apply this at the shell level for every section. This native-window adjustment is macOS-only; iPhone uses its existing safe-area navigation bars. |
| iPhone navigation | `PhoneRootView` uses the same glass controls for the header and four-tab bar across primary pages, More destinations and pushed details. Use its safe-area bar for the floating tabs. Long localized page titles can move to their own row at accessibility text sizes. Security titles retain their fixed control positions. |
| File chooser, search and help | Use the platform page and panel components for portfolio selection, new portfolios, loading and search. Guided help keeps its contextual placement and uses shared action styling. File pickers, alerts and external sign-in use their system presentations. |
| Editors and import review | Use `SheetLayout` or the feature editor on Mac and `PhoneCard` and `PhoneAction` on iPhone. `PhoneTaskLayout` keeps save and import actions above the bottom safe area. The task header provides Cancel and replaces the tab bar for booking and import-review routes. |

Use the [workflow inventory](workflow-coverage.md) for the section and detail
routes on both platforms. The existing section scenes and the overview, menu,
booking and privacy variants provide entry points for the
[manual screenshot workflow](screenshots.md).

## Common patterns

- **Charts:** Use [AppCharts](../../src/Shared/App/AppCharts/README.md) on both platforms. Keep the same marks, axis formats, colors, legend and accessible values. The Mac chart inspects a point on hover and pins on click; the iPhone chart uses a tap to pin and a second tap to clear. The iPhone overview also follows a horizontal drag and keeps the last selected point when the finger lifts. Use the directional chart overlay so vertical swipes continue to scroll the page. Wrap wide heatmaps in their shared horizontal scroll and keep data available through VoiceOver.

- **Pages:** Use `PageTitle` for a fixed heading and `ContextPageTitle` when the heading also selects the current context. Use their action areas for page commands and `MoreActionsMenu` for secondary commands at the scope they affect. Use shared style values for panel insets and page spacing.
- **Tables:** Use the existing `SortableTable`, `TableColumnSort`, and `TableSortHeader` helpers from [TableSorting.swift](../../src/Shared/App/AppCharts/TableSorting.swift) where sorting is needed. Keep selection and row actions consistent with the owning feature. Format financial columns through the shared formatters and privacy components; verify sort behavior with values hidden.
- **Dialogs:** Use `SheetLayout` for the shared title, validation message, content, and action footer where it fits the workflow. Keep Cancel and the primary action in that footer, with Escape and Return behavior provided by the shared layout. Reuse the existing [editor host](../../src/macOS/CockpitApp/DesignSystem/NativeEditor.swift) for supported entity editors; new features follow the boundaries in [Add a feature](development.md#add-a-feature).

Before implementation, identify the applicable patterns and the expected user-visible outcome. If a new shared pattern is needed, add its rule and reference component here in the same change. Describe necessary deviations and unresolved requirements in the change report or PR description. Open baseline work is to audit existing screens against these standards; record concrete gaps as they are found without claiming coverage of untouched screens.

- **Transaction entry.** Use DesignSystem's `BookingEditorLayout`, `BookingCard`, and `BookingField` for a compact cash sheet and a wider trade sheet with details and settlement side by side. On Mac, put the optional time field beside the date and show the optional note below the main fields. On iPhone, use the Additional details disclosure for optional time and note to save vertical space. Keep validation and the Cancel/Save footer visible when the form scrolls. `Save & New` is available for new entries and advances the draft's document stamp only after a successful commit. Preserve existing statement amounts unless the user enables calculation from price. Use `FinancialValue` for summaries and suppress all inputs while privacy mode is active.
- **Journal scope.** Use the Bookings feature's `BookingScopePicker` and `BookingScopeMenu` for a searchable single selection with separate account, portfolio, and group categories. Keep full names and disambiguation, mark the selected row with a check, and preserve existing scope and visibility semantics. On Mac, put search directly above the table after the filters and selection controls. On iPhone, use the existing search and add-action row in the list header.
- **Transaction import.** In the Mac File menu, open `BookingImportPanel` as a sheet via Import → Transactions. Reuse the same format, destination and preview flow as Import & Export, with preview and commit as separate actions. iPhone uses the corresponding import screens under More → Import & Export because it has no File menu.
- **Investment plans.** On Mac, use `SortableTable` with alternating native row backgrounds. Size the table for all its rows and clip the panel content to the panel corner radius. The plan listing scrolls with the page on both platforms.

- **Guided help:** Keep the real workbench mounted and interactive. Use compact contextual cards close to their targets, with short copy and one primary action. Anchor to the actual control, keep it uncovered, and clamp the card to the viewport. Reserve centered cards for the welcome and finish. Use DesignSystem's `guidanceTarget(_:)` with the `guidanceTarget` environment value for layout-neutral highlights; highlights never intercept pointer or accessibility events. Explain the target in text as well as color. Without an open file, show genuine empty states and disable document actions; never generate portfolio data for a tour. File dialogs use their usual confirmation and cancellation behavior.

- **Linked portfolio files:** Keep opening a linked file distinct from importing a backup. Show when saving is in progress, when the file has been written, and when edits stay on the device. Use the existing Mac status bar and the iPhone Portfolio section in Settings. Offer retry on failure and give the recovery entry a clear name in Recent portfolios.

## iPhone patterns

Keep Overview, Performance, Securities and More in the bottom navigation.
Keep tab captions close to their icons and preserve full button hit targets.
Put Transactions in the Portfolio group under More. The Performance tab
opens the existing return report. Put its
period control in the chart card, alongside chart profiles, and show the
return metrics below the chart. Use compact rows with a title, secondary context
and at most one trailing figure, then open a dedicated detail page. Group
edit fields vertically and keep their validation state when a commit fails.
Dismiss the keyboard before changing the active screen.
Show file destinations before asking for files, then preview and commit
separately. Use `PhoneCard`, `PhoneRow` and `PhoneAction` for these patterns,
and the same `FinancialValue` and `FinancialContent` as on Mac.

Use `PhoneSelectionMenu` for long selections such as a benchmark security:
let the selected name wrap at large text sizes and announce it as the
control's accessibility value. Use the brighter phone accent on dark
surfaces for selected navigation and icon labels.

Keep the iPhone overview focused on the portfolio value. Use an abbreviated
period button with the full period available to accessibility, remember the
last period, and put scope selection in Report settings. Show a non-default
scope as text. Rank the overview's visible holdings by market value in a
common currency at the report date. Put positions that cannot be valued
or converted last. Use alphabetical order while financial values are hidden.
Keep Language and Data freshness under More → Manage App → Settings. Put
Switch portfolio and Import & Export directly in Manage App. Reopen the most
recently opened file at launch and leave the chooser available if it cannot be
opened.

Keep the iPhone securities directory focused on securities in the portfolio.
Use its search field for local records and keep manual entry available.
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

For dashboard layouts, use labeled move actions in the column and widget menus
on iPhone. Display columns in order down the page. Use the shared widget
settings and chart profile fields in the platform editor, preview with the
live dashboard renderer, and commit the whole draft with one Save action.

Account and securities account details use their own report scope. Opening a
detail must not change the main overview’s scope. Show the linked cash account
separately from securities value, and open the transaction journal with the
current account, portfolio or group selected. On iPhone, use an expandable row
for position metrics and a separate action to open the security.

For bulk actions on iPhone, enter selection mode explicitly. Mark selected
rows visually and through accessibility, show the count next to the actions,
and limit the actions to the displayed selection. In the iPhone journal, offer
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
