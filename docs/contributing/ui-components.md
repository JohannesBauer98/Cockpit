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
| Mac searchable selection | [SelectionPopover, SelectionOptionRow, SelectionFieldLabel](../../src/macOS/CockpitApp/DesignSystem/SelectionPopover.swift). Provide the title, search, optional filters, grouped rows, and a footer for multi-selection. |
| iPhone surface, compact menu, action, or editor | [PhoneCard, PhoneSelectionMenu, PhoneAction, PhoneTaskLayout](../../src/iOS/CockpitPhoneUI/DesignSystem/PhoneDesign.swift). Use [PhoneScopeMenu](../../src/iOS/CockpitPhoneUI/DesignSystem/PhoneScopeMenu.swift) for journal and report scopes. Keep long choices readable with large Dynamic Type. |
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
| Overview, Performance Returns, security history, account balance history | Already keep plot controls in the card. Overview, Returns, and security history now share the Mac header layout. Account balance still uses `PanelTitle`; migrate it when changing that card. |
| Performance Risk | Mac had two separate rows of plot controls; iPhone used a separate controls card. The risk settings now use a menu within the chart card on both. The report period remains at report level. |
| Performance Benchmark | The security picker is now in the benchmark chart card on both platforms, including before a benchmark is selected. The report period remains at report level. |
| Payments | The period, scope, and gross/net choice apply across the chart, matrix, calendar, and bookings. Keep them together at report level. Chart grouping and cumulative display now use the chart menu on both platforms. Keep matrix grouping with matrix controls and calendar year with the calendar. |
| Allocation | Reporting scope belongs in the page header. Currency belongs with the market distribution. Classification selection stays above its related distribution cards and comparison table because it changes all three. |
| Currency history and grouped accounts | Currency pair and history window already sit above the rate plot on both platforms, but currency history uses its own presets and controls. Grouped Accounts already separates its report period from the chart metric. Reuse the standard chart header and metric control when migrating those views. |
| Dashboards | The page-level Chart Profiles action manages a library for multiple widgets. A widget's own profile, interval, and layout remain in its editor. This avoids a copy of the same library action on every card. |
| Bookings and Allocation selections | The Mac journal and report scope now share a searchable popover and row style. Allocation assignments use those same rows with checkboxes and a confirmation footer. The iPhone journal, Allocation, and Report Settings share the grouped scope menu. The iPhone assignment editor remains a dedicated touch form with explicit confirmation. |
| Date filters | Reporting and quote charts share the date editor. The Mac journal still has an inline date popover and a clear action; the iPhone journal uses date fields in its filters. Share the From/To form when aligning these filters and preserve the journal's independent range and clear action. |

For an implementation, update the relevant screenshot scenes, keep the
workflow tests current, and use the [UI change checklist](ui-guidelines.md#ui-change-checklist)
to report what was actually verified. For the Mac selection comparison use
`transactions-scope`, `allocation-scope`, and `classification-picker`. On
iPhone `allocation-scope` shows the active scope trigger. For
chart controls use `performance-chart-controls-dark`, `risk-chart-controls-dark`,
`benchmark-chart-controls`, and `payments-chart-controls-dark` on Mac; use
`risk-return`, `benchmark`, and `payments-chart-controls` on iPhone.
