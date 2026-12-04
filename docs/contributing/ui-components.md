# Cockpit UI components

Use this catalog with the [UI guidelines](ui-guidelines.md). It covers component
choices and records differences found by reading the source. Runtime appearance
and accessibility still need manual review.

## Where controls belong

| Effect of the control | Placement |
| --- | --- |
| Switches the main view, such as Market Values / Classifications | Under the page title, before the view's content. |
| Changes the whole report, such as reporting scope or the period for Payments | In the page header or a single report settings area on iPhone. If a chart anchors the page, its header can provide the report period once. |
| Changes one plot, such as its profile, measure, grouping or quote window | Inside that card, to the right of the heading on Mac and directly above the plot on iPhone. At smaller widths, keep the controls below the heading in the same card. |
| Changes a table or its rows | At the table header or in the row's own menu. |
| Confirms or cancels an edit | In the task footer. Keep both actions reachable while the content scrolls. |

Use one place per control at each scope. When a setting changes both a chart
and a table, such as payment grouping, expose it in the header of the active
view. Keep chart controls available when a chart is loading or empty. Keep
plot overlays for reading data points. Label settings by purpose and expose
the current value visually and to accessibility. Use a visible primary action
for the next step, a light green control for chart settings, a neutral
secondary button for Cancel, and a destructive role for deletion.

## Reuse before adding another component

| Need | Existing component |
| --- | --- |
| Mac page, card, and chart headers | [PageTitle, Panel, PanelTitle](../../src/macOS/CockpitApp/DesignSystem/Design.swift); [ChartPanelHeader](../../src/macOS/CockpitApp/DesignSystem/ChartPanelHeader.swift) for trailing controls with a stacked fallback. |
| Chart rendering, period, profiles, settings | [AppCharts](../../src/Shared/App/AppCharts/README.md) for rendering and interaction; [ChartControls](../../src/Shared/App/AppCharts/ChartControls.swift) for period, metric, profiles, and settings menus. |
| Searchable selection and filter fields | [SelectionFieldLabel](../../src/Shared/App/AppCharts/SelectionFieldLabel.swift) for the visible value, icon and chevron. On Mac use [SelectionPopover and SelectionOptionRow](../../src/macOS/CockpitApp/DesignSystem/SelectionPopover.swift) for a searchable list of choices and a footer for multi-selection. |
| Mac table selection | [SelectionActionBar](../../src/macOS/CockpitApp/DesignSystem/SelectionActionBar.swift) for selected count, compact commands, and clear. The securities directory uses [TableSelectionMark](../../src/macOS/CockpitApp/DesignSystem/TableSelectionAppearance.swift) for a teal row accent and visible check. |
| iPhone surface, compact menu, action, or editor | [PhoneCard, PhoneSelectionMenu, PhoneAction, PhoneTaskLayout](../../src/iOS/CockpitPhoneUI/DesignSystem/PhoneDesign.swift). Use [PhoneScopeMenu](../../src/iOS/CockpitPhoneUI/DesignSystem/PhoneScopeMenu.swift) for journal and report scopes. Keep long choices readable with large Dynamic Type. |
| Mac detail navigation and page modes | Use [WorkbenchBackButton and the adaptive picker](../../src/macOS/CockpitApp/DesignSystem/WorkbenchNavigation.swift) to return to a parent directory or switch between subpages. Keep the localized destination in the button label. |
| Mac editor and secondary actions | [SheetLayout](../../src/macOS/CockpitApp/DesignSystem/Design.swift) and [MoreActionsMenu](../../src/macOS/CockpitApp/DesignSystem/ContextPageTitle.swift). Use a confirmation dialog for destructive changes. |
| Loading, no results, warnings, and financial privacy | [EmptyPanel](../../src/Shared/App/AppCharts/EmptyPanel.swift), [DataWarnings](../../src/Shared/App/AppCharts/DataWarnings.swift), [FinancialValue and FinancialContent](../../src/Shared/App/AppPresentation/FinancialVisibility.swift). |

Keep available options, validation, persistence, and report calculations with
the owning feature. When two features share an interaction, extract its
presentation and pass in state and actions. For example, the journal scope
chooses an owner immediately, while allocation assignments stage several assets
until confirmation. They can share rows and search without changing what the
selection does.

## Placement audit

| View | Finding and decision |
| --- | --- |
| Overview, Performance Returns, security history, account balance history | Keep plot controls in the card. The account balance card contains the valuation date, period and step chart on both platforms. iPhone also links to account report settings from the card. |
| Mac Performance | Reporting scope stays at the right of the page heading. Put the period in the Returns, Risk and Benchmark chart headers, and in the Income and Securities table headers. Returns uses the same soft petrol controls for profile, profile management and period. |
| Reporting on iPhone | Use the same scope field above Performance and its subreports, Allocation, Trades, Payments and Dashboards. Put the period inside the chart or list controls, including the loading and empty states. Payments keeps its period with the other controls shared across its views. |
| Mac Trades | Keep reporting scope in the page heading and period and filters in the positions card. Use the securities table's petrol selection mark, asset tile and striped rows. Place the selected trade in a sibling inspector with its result, return, position details and linked source bookings. |
| Investment Plans | Use the Trades layout on Mac with a native plan table and a sibling inspector. Put Edit in the inspector heading, then amount, interval and details. On Mac and iPhone, place Book Month before the due-date workflow. Use a `SheetLayout` on Mac and a `PhoneTaskLayout` on iPhone to review the month, booking date, type, destination and amount. Keep Generate Transactions in the fixed Mac inspector footer and enable it after a current preview has due dates. Stack both cards at narrow widths. |
| Mac Payments | Keep reporting scope in the page heading. Put period and gross/net below it because they apply to every payment view. Chart grouping and cumulative display stay in the chart menu. |
| Allocation | Reporting scope belongs in the page header. Currency belongs with the market distribution. Classification selection stays above its related distribution cards and comparison table because it changes all three. |
| Currency history and grouped accounts | Currency pair and history window already sit above the rate plot on both platforms, but currency history uses its own presets and controls. Grouped Accounts already separates its report period from the chart metric. Reuse the standard chart header and metric control when migrating those views. |
| Currency converter | Use the full content card on Mac, with equal space for the source and result and the swap button between them. On iPhone and in narrow windows, stack the same fields. Put the rate date above the fields and the saved reference rate below them. |
| Dashboards | Keep Edit Dashboard and the reporting scope in the page header. Use a separate Mac inspector panel with the widget name, column and a fixed footer. Group the shared asset and return chart settings into General, Chart Profile and Appearance. Allow long values to wrap. The profile editor saves changes to the shared library without changing the widget's selection or unsaved dashboard layout. |
| Bookings and Allocation selections | Give the journal's account, type and period fields the same selection label. Mark active filters and keep Reset Filters beside them. Show one searchable list grouped by account, portfolio or group on Mac, and native grouped menus on iPhone. Allocation assignments use the same Mac rows with checkboxes and a confirmation footer; iPhone keeps its touch form with explicit confirmation. |
| Selected securities and bookings | Both Mac tables use the same action bar. The securities directory adds teal row highlighting and a check while keeping native table selection. iPhone adapts the securities bar to touch, with icon buttons in an explicit selection mode. |
| Date filters | The journal keeps an independent range. On iPhone it uses the same From/To editor as reporting and quote charts, applying both dates together on confirmation. Mac uses a popover. Either platform can clear the date filter separately. |

### Mac navigation by destination

| Destination | Navigation and layout |
| --- | --- |
| Overview, combined wealth, property financing, construction and valuations | The workspace menu and global actions stay available above the report. Chart configuration stays in each chart header. |
| Securities, accounts and property holdings | Opening a detail provides a labeled return to its directory. Securities and journal selections expose commands together above the selected rows. |
| Account groups and dashboards | The title opens the context menu. Its tooltip includes the full group or dashboard name. |
| Performance, allocation, trades, payments and currencies | Page and status pickers size to their translated choices. Their menu presentation uses the same filter or report selection. |
| Property units, rental management, property journal and cash flow | Each local view picker stays with the records it controls. Adding a record and saving a financial edit use the workbench primary button style. |
| Investment plans and transactions | The plan inspector and booking editor keep their commit actions beside the preview or form. The journal's date filter confirms the range in its own popover. |
| Watchlists and settings | In a narrow watchlist the member header also selects the list. Settings exposes its four categories above the active form. |
| Import and export, portfolio chooser and guided tour | A contextual import links back to its originating account. Recent files expose secondary actions in the row menu. The tour retains its contextual navigation and primary action. |

For an implementation, update the relevant screenshot scenes, keep the
workflow tests current, and use the [UI change checklist](ui-guidelines.md#ui-change-checklist)
to report what was actually verified. For the Mac selection comparison use
`transactions-scope`, `allocation-scope`, and `classification-picker`. On
iPhone `allocation-scope` shows the active scope trigger. For
chart controls use `performance-chart-controls-dark`, `risk-chart-controls-dark`,
`benchmark-chart-controls`, and `payments-chart-controls-dark` on Mac; use
`risk-return`, `benchmark`, and `payments-chart-controls` on iPhone.
