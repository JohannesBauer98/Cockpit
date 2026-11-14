# Architecture readiness: implementation and follow-up

## Original implementation record

This work follows the repository execution policy. Tests, builds, simulator runs,
captures and PP oracle runs were outside the original implementation scope.

| Step | Work | Status |
| --- | --- | --- |
| 1 | Isolated worktree, branch and repository hygiene | Implemented |
| 2 | Focused guides, recipes, decision records and workflow inventory | Implemented |
| 3 | Source-only inspection and focused tooling coverage | Implemented; not executed |
| 4 | Shared report and market-data services for both apps | Implemented |
| 5 | Narrow compatibility surface and feature ownership | Implemented: Currencies migrated; remaining bridge bounded |
| 6 | Split large source and test files with stable entry points | Implemented |
| 7 | Reviewed PDF helpers and shared oracle execution | Implemented; no oracle run |
| 8 | Diff review and Git delivery | Source reviewed; delivered through this branch and PR |

## Refinements to the initial analysis

- Preserve shared Xcode workspace metadata; ignore only per-user state.
- Keep the documented legacy environment-variable fallback.
- Keep execution opt-in, including source-only inspection and optional hosted checks.
- Move shared components based on their actual consumers; filenames alone do not
  prove a screen is misplaced.
- Compare PDF helper bodies before consolidating; repeated names alone are insufficient.
- Preserve the reporting behavior of the current main branch during service extraction.

## Delivered boundaries

- AnalysisState owns ReportSettings and OverviewCalculator; MarketDataState owns
  MarketDataCoordinator. Both apps compose these services with explicit policies.
- DesignSystem owns generic controls; DesktopComponents owns reusable domain-aware
  Mac editors. Currencies depends on CurrencyWorkspace and no longer requires
  AppInterface or DesktopComponents.
- FeatureModel retains existing consumers while report callbacks are removed.
  A recorded property baseline rejects growth; further migrations can shrink it.
- AppPresentation is grouped by feature without new dependency cycles. Dashboard
  report families, import UI and PhoneModel workflows have separate source files.
- Seven iPhone scenario files extend the existing XCTestCase. Test identifiers and
  Xcode registration are retained; affected-test selection reads the full directory.
- Seven PDF adapters share the two existing line-normalization modes. Numeric
  parsing, dispatch priorities and public reference artifacts are unchanged.
- Current oracle runners share compiler invocation and runtime provenance.
  Specialized fixtures and explicitly pinned candidates retain their entry points.

## Integration with current main

The branch incorporates main at 0af31b10. Its shared default period, preceding-close
custom anchor, independent iPhone home overview/cache, online security discovery,
asynchronous database opening and new UI components are retained. The 58 current
iPhone test definitions are organized into the seven scenario files. Domain-aware
TransactionInspector and SecurityEditorLayout follow their consumers into
DesktopComponents; generic chart, selection and loading controls stay in DesignSystem.

## Review and execution record

Source and diffs were reviewed. The view registry generator updated tracked source
for the new shared-service suite. No tests, builds, source inspection, simulators,
screenshots or PP oracle executions were run.

Added test definitions cover stale/cancelled requests, failed quote persistence,
idempotent saves, report preferences, PDF line preservation, split scenario
discovery, source inspection routing and oracle pin/provenance contracts. Their
results remain pending until explicitly requested execution.

The retained PP source directory was unavailable in these worktrees. The PDF
change extracts matching existing helper bodies without changing import rules;
no new upstream financial comparison is claimed. Existing reference evidence is
preserved. Full platform runtime compatibility is not established by source review.

## UI checklist

- **Components and patterns — Verified by source review:** Existing view bodies
  and controls are reused under clearer ownership; no visual redesign.
- **Languages and values — Open:** English/German runtime review not run.
- **Privacy — Open:** Runtime masking and accessibility review not run.
- **Content states — Open:** New service test definitions not executed.
- **Layout and access — Open:** Neither app was launched; interaction, appearance,
  Dynamic Type, keyboard and VoiceOver verification remain manual.

## Follow-up implementation

| Area | Implemented in this follow-up | Evidence status |
| --- | --- | --- |
| Desktop dependency declarations | Every Mac feature has a required `desktopFeatureDependencies` row. The evaluated graph bans direct and indirect `AppInterface` edges from Analysis, Currencies, Payments, Planning and DesktopPortfolioControls. | Source inspection, evaluated graph and Mac build passed. |
| Compatibility guard | The source snapshot covers `FeatureModel` declarations, including multiline class attributes and named setters. The three planning lifecycle callbacks and forwarding methods were removed. | Source inspection and tooling tests passed. |
| Localization and affected checks | Inspection distinguishes plain percent text from printf escapes. The iPhone planner explains selected scenarios and runs the full suite when shared source or XCTest helpers cannot be mapped safely. | Source inspection and tooling tests passed. |
| Shared service checks | Controlled continuations cover late and cancelled reports, home cache reuse and invalidation, and dividend and exchange-rate updates under both policies. Missing signals fail within five seconds. | `view.shared.services` passed in the Mac suite. |
| Payments | Both apps call `paymentReport` for scope, period and the calculation; the apps retain presentation and cancellation. | The Mac scope and payment checks passed. |
| Planning and watchlists | Mac Planning receives the document session. AppShell routes due runs to `PlanningStore`; Watchlists observes quote and overview services. Both apps use `PlanPreviewSnapshot.apply`. | Mac plan checks and the targeted iPhone plan scenarios passed. |

**Follow-up verification:** Source inspection reported 12 features, 370 reference
cases and 3,229 preserved artifacts. The 94 Python tooling tests, four SwiftPM
XCTest tests, 38,713 native checks and 2,021 Mac view checks passed, as did the
fresh-install and English localization checks. The Mac debug app and unsigned
iPhone device build succeeded. Recorded PP comparisons remain evidence for their
original scope. No new PP oracle comparison or screenshots were run.

All 58 iPhone UI scenarios ran on two disposable iOS 27.2 simulators. The full
pass succeeded for 53 scenarios. The other five passed in targeted runs after
correcting test navigation, injecting a weekday date for the plan scenarios and
waiting for the security detail controls to finish laying out. The final evidence
combines that full pass and the targeted reruns.

UI review for this follow-up: existing controls and privacy wrappers were
retained in source. The Mac short-period payment scene selects an account, and
the iPhone payment matrix and plan-run scenes use fixed dates. Appearance,
privacy masking, layout, keyboard interaction and accessibility in the visible
Mac app still need a separately requested runtime pass. The headless Mac checks
include language handling and the shared loading, error and cancellation cases.

The plan preview records the project identity, revision, plan, optional security,
cutoff and reviewed dates. Each app validates the active document stamp and its
UI confirmation before committing through `DocumentEditing`. The shared apply
step recomputes the transactions using the captured cutoff, rejects changed dates,
then updates the transactions and plan links together. The iPhone preserves its
requirement for a nonempty generated batch. Automatic due runs still belong to
`PlanningStore` and the document lifecycle.

For a later requested runtime pass, use `payments.dividendpresentation`,
`session.planpreviewchecks` and `view.shared.services` as focused Mac checks.
On iPhone, cover `testPaymentCalendarMatrixCSVAndLinkedBooking`,
`testInvestmentPlanGeneratesLinkedBookingAndKeepsItOnDeletion`,
`testAutomaticPurchasePlanRunsOnceWhenReopeningPortfolio` and
`testWatchlistQuoteUpdateAndRefreshAfterReopening`. Also exercise changing the
cutoff or document after preview and confirm that no stale booking is saved.

## Next migrations

Analysis now receives document access, report settings and overview state in
AppShell. The existing chart profile editor is injected at that boundary. Both
apps use the `AnalysisState` benchmark request, which retains the selected
scope and reporting dates. A shared service check exercises an account whose
first deposit is later than the client's first deposit.

Analysis, Payments and Planning use `DesktopPortfolioControls` to reach common
Mac controls without reaching `AppInterface` in the package graph. Legacy
adapters remain in `DesktopComponents` for the seven targets below.

These are proposed migrations. A predecessor is the interface or control that
should be available before changing the feature's composition. Rows can proceed
independently once their predecessors are ready. The checks are recommendations
for a separately requested run; follow the [manual verification guide](../contributing/verification.md#desktop-feature-boundaries).

| Consumer target | Predecessor | Interface to inject | Removable direct dependency | Focused verification |
| --- | --- | --- | --- | --- |
| `FeatureAccounts` | Payments' explicit period controls; pass ledger navigation and editor actions from AppShell. | `DocumentReading` for typed account and depot reports, `DocumentEditing` for group edits, and explicit report options or `ReportSettings`. Keep navigation and contextual import as callbacks. | `AppInterface` | `accounts.ledgerdetailreports`, `accounts.groupmemberlist`, `session.appmodeltypedgroupchecks`; preserve the ledger's scope when report scope changes. On iPhone, use `testLedgerReportsAndJournalKeepTheirOwnScope` if shared ledger behavior changes. |
| `FeatureAllocation` | Payments' period and scope bindings and Analysis' explicit overview input. | Document access for taxonomy edits, `ReportSettings` for scope and options, and the overview result or `OverviewCalculator`; keep rebalancing math in Core. | `AppInterface` | `allocation.assignmentlist`, `allocation.rebalancingview`; include unassigned and inactive assets. On iPhone, use `testClassificationAndRebalancing` if shared inputs change. |
| `FeatureBookings` | Existing `BookingsStore`; give shared journal and reversal controls explicit actions before switching the page. | Document reads and stamped delete/reversal operations from `BookingsStore`; pass editor, copy and import navigation from AppShell. | `AppInterface` | `bookings.bookingjournal`, `bookings.bookingcopydraft`, `session.appmodeldeliveryreversalchecks`; include stale selection and paired bookings. For shared changes, use iPhone `testDuplicateCashBookingAndReverseDelivery`. |
| `FeatureDashboards` | Explicit scope and options from Analysis; migrate the shared chart profile sheet to document access. | `DocumentReading` and `ReportSettings` for materialized report inputs; `DocumentEditing` for layout and profile mutations against the authoritative document. | `AppInterface` | `dashboards.dashboardlayoutediting`, `dashboards.savedchartprofileeditor`, `dashboards.commentedchartprofilesave`, `dashboards.dashboardclientseriesselection`; if report assembly changes, use iPhone `testDashboardUsesSavedChartProfileAndLayout`. |
| `FeatureImports` | Existing `ImportStore` and `DocumentSession`; expose shell file actions and move draft tracking off `FeatureModel`. | `DocumentReading` for the current stamp, `ImportStore` for duplicate detection and stamped commits, and focused callbacks for draft registration, file selection, export, backup and restore. | `AppInterface` | `imports.pdfimportreview`, `bookings.contextualbookingimport`, `session.appmodelpositioncsvchecks`, `session.appmodelsecuritycsvchecks`; check cancellation, duplicates and deselected files. For shared changes, use iPhone `testMappedCSVImport` and `testAccountPDFImportRoutesBothLegsToTheChosenAccounts`. |
| `FeatureSecurities` | Planning's explicit quote controls and Analysis' scope input; give the shared discovery, detail and event controls focused inputs. | Document reads and edits, `MarketDataCoordinator` for quote work, report settings for scoped holdings, and shell callbacks for editors, navigation and PP account state where needed. | `AppInterface` | `securities.securitydiscoveryproviders`, `securities.historicalsecuritypositions`, `securities.securityplanlaunch`, `session.automaticquotes`; include cancellation and latest versus historical quotes. For shared changes, use iPhone `testOnlineSecuritySearchDefaultsToYahooAndKeepsSelectedProvider`. |
| `FeatureSettings` | Draft registration from Imports, report settings from Analysis, and explicit provider and PP account bindings from AppShell. | Document/session access for portfolio preferences and history, `ReportSettings` for cost method, `MarketDataCoordinator` for rates and provider configuration, and values/actions from the shell for sign-in, language, privacy and sidebar preferences. | `AppInterface` | `session.appmodelportfoliolifecyclechecks` plus the Mac language modes and a visible settings pass for language, privacy, history and credential actions. For shared changes, use iPhone `testLanguageSettingAppliesAfterRelaunch`, `testGermanPrivacy` and `testPPIDSignInSignOutAndCancel`; fixture authentication does not cover a live browser login. |

For each migration, remove `import AppInterface`, the direct dependency in the
feature's manifest row, and its exception in `LEGACY_BRIDGE_FEATURES` in the same
change. Remove unused bridge callbacks, methods and snapshot signatures only
after their last consumer moves. `DesktopComponents` and AppShell still use
the bridge, so removing the seven direct edges will not by itself retire it.
Once those consumers and their tests no longer need it, remove the target and
its compatibility policy together. Use the [architecture rules](../contributing/architecture.md#desktop-feature-dependencies)
for new Mac features and the [pinned PP source setup](../../tools/oracle/README.md#retain-the-pinned-source)
when the work needs upstream comparison evidence.
