# Architecture

Cockpit has separate SwiftUI interfaces for Mac and iPhone with one active local SQLite database per app session. Portfolio Performance (PP) XML is its interchange format. The app links the native Swift package and Apple system frameworks. Python and Java are development tools.

The [source layout](SOURCE_LAYOUT.md) locates each target under Shared, macOS, or iOS.

## Dependency boundaries

```mermaid
flowchart TD
    Mac["macOS<br/>CockpitLauncher and AppShell<br/>Desktop features and DesignSystem"]
    Phone["iPhone<br/>CockpitPhone Xcode app<br/>CockpitPhoneUI and touch workflows"]
    subgraph Shared["Shared Swift package"]
        App["AppSession and AppContracts<br/>FeatureState, AppPresentation<br/>and AppCharts"]
        Domain["PortfolioCore, imports<br/>and market data"]
        Store["PortfolioPersistence"]
        App --> Domain
        App --> Store
    end
    Mac --> App
    Phone --> App
    Store --> SQLite[("Local SQLite")]
```

Arrows show the main relationships between groups. `Package.swift` defines
the exact dependencies. Neither app depends on the other, and the shared
targets do not depend on either app.

| Swift target | Owns |
| --- | --- |
| `PortfolioCore` | Portfolio models, exact ledger commands and financial rules |
| `ImportKit` | Import contexts, previews, batches and exact shared parsing helpers |
| `PDFAdapters` | Provider folders and generated prioritized dispatch; depends only on ImportKit and Core |
| `PortfolioIO` | XML graphs, CSV/Flex translation, PDF composition and XML-safe import application |
| `PortfolioPersistence` | SQLite, migrations, atomic writes, undo/redo and backups; reexports the Core ledger command API |
| `PortfolioMarketData` | Providers, transport, authentication and credential storage |
| `AppContracts` | DocumentReading/Editing, stamps, report selections, language/resources and shared session values |
| `AppSession` | Shared document lifecycle, revision checks, history, backup and bounded PDF loading |
| `MarketDataState` | Shared provider discovery and configuration, quote and dividend requests, merging and warnings |
| `AppPresentation` | Shared value formatting, privacy and dashboard reporting adapters |
| `AnalysisState` | Shared risk comparison series and trade rows, including filters and linked transactions |
| `AppCharts` | SwiftUI/Swift Charts plots, palettes, axes, legends, heatmaps, and pointer or touch inspection |
| `AppInterface` | Mac compatibility API; callbacks are bound by AppShell, with no feature dependencies |
| `CockpitPhoneUI` | iPhone navigation, pages, file pickers and lifecycle hooks; used by the Xcode app target |
| `DesignSystem` | macOS components, desktop layout and split editors |
| `Feature*` (Mac feature targets) | Feature-local State and Views; shared layers only, no peer imports |
| `CockpitApp` | SwiftUI scene, navigation and AppShell service composition |
| `CockpitLauncher` | Thin executable app entry point |
| `ReferenceCases` | Manifest-backed reference resolver used only by check executables |
| `PortfolioCLI` | Developer workflows and provider probes |
| `PortfolioChecks` | Native domain and adapter check registries |
| `PortfolioViewChecks` | Headless checks of compiled feature state and app services |

Ship the same feature and financial semantics on both platforms. Share types, commands, workflow state, and presentation data below the UI. Platform-specific navigation, file pickers, scene lifecycle and control layout belong in the respective app. Update both consumers of a shared feature in the same change.

Keep domain rules in Core. Adapters translate at their own boundaries. The app composes those adapters, resolves current entity IDs, and owns the UI lifecycle. Keep calculations outside SwiftUI views and inject dependencies for checks that exercise application state.

## Storage and numeric contracts

- Use `Decimal`, exact decimal strings, or scaled integers for financial values. PP scales money by 10² and shares and quotes by 10⁸. Floating-point values are used for derived statistics and charts, and at provider boundaries where an original comparison establishes the conversion and rounding rule.
- The file catalog stores paths, names, open timestamps and bookmarks for linked files. SQLite owns the portfolio. Open existing databases with validation before writing. Create new databases exclusively and provide separate output paths for backups and exports.
- Active SQLite files on Mac and iPhone use DELETE journaling. Opening a valid older WAL portfolio with its sidecars lets SQLite merge committed changes before switching modes. Rollback journals still protect writes. The current revision, undo and redo share compressed document blocks. Old JSON, compressed snapshots and compact history are migrated without changing the recorded states. Undo and redo retain up to 30 states.
- AppSession opens a linked file through file coordination into a private working directory. Before a mutation it records a recovery marker. It then publishes a complete SQLite backup with an atomic replacement after checking the linked file's fingerprint and unresolved file versions inside the coordinated write. The two apps share this protocol. iCloud distributes complete files and can deliver changes asynchronously. Cockpit does not merge portfolios; failed writes preserve the working database for recovery. Closing a synced portfolio discards the working directory. Backup imports remain independent copies.
- An asynchronous result must match the originating project and revision before it can be applied. Reload failures and project or report-scope changes invalidate outstanding work. File replacement and restore bind their confirmation to the original project state.

## XML and legacy data

PP 0.90.0 uses XML format version 70. Import resolves relative and ID-based references. Export writes definitions in reading order, rebuilds references, and checks the model against a native re-import. Preserve unknown elements, attributes, comments, and processing instructions. Reject edits whose reference targets or text boundaries cannot be preserved. An unedited document can be exported byte for byte.

Hydrate only metadata missing from older snapshots, including known attributes, groups, quote details, or chart profiles. The exact hydration rule depends on the versioned field. An explicitly empty value or a deliberate deletion remains authoritative. Embedded XML supplies preservation metadata while SQLite supplies current values and transactions.

Preserve the distinction between a missing chart configuration and an explicitly empty one. Interpret known series and styles from their original wire values, protect unknown values, and check reference integrity and XML compatibility before committing a profile edit. Separate native metadata preservation from what the PP 0.90.0 loader accepts.

## Reporting

`ReportScopeSelection` stores a scope ID. `preparePortfolioReport` resolves that ID against the current authoritative document. A weighted group applies its weights to the constituent data before calculating combined returns. Keep account and securities portfolio weights distinct in SQLite. PP XML stores group targets as bare IDs, so overlapping account and portfolio IDs can make a group unrepresentable.

Dashboards use a materialized report document. Scope-specific widget data stays within that context and benchmarks can still use external quotes. Never persist or export a materialized or weighted report document. Resolve a transaction ID against the current `DocumentReading.document` when opening an editor.

Treat unknown FX rates or valuation gaps as missing values. A cumulative chart must stop presenting a complete series after an unvalued movement. Opening-day details for payment charts are calculated separately from the performance anchor. Chart display rules stay separate from stored values.

## Preview and commit

```mermaid
flowchart TD
    File["Selected import file or batch"] --> Parse["Parse into a preview without writing to SQLite"]
    Parse --> Review["Review targets, warnings and selected items"]
    Review -->|Cancel| Keep["Active portfolio stays unchanged"]
    Review -->|Confirm selection| Check{"Targets and document revision still valid?"}
    Check -->|No| Keep
    Check -->|Yes| Save["Apply the validated selection as one SQLite change"]
    Save --> Undo["Undo restores the previous state"]
```

Parse each input into a preview. Validate selected accounts, portfolios, and securities by type and ID. The preview can show warnings, protected variants, explicit skips, and source-file IDs. A preview error blocks the selected commit.

For PDF batches, share the security context across successful parses and keep each individual preview immutable. Assemble the selected files afresh when selection changes. Selected bookings may still refer to a security introduced by a deselected file. Perform bank-specific reconciliation after selection and preserve both file IDs for merged results. Reject ambiguous matches before applying duplicate detection and committing one undoable change.

CSV preview applies each complete row to a temporary candidate. Failed rows leave the candidate unchanged and errors remain visible at batch level. Trade pairs share a `crossEntryId`. Their account side has zero shares and empty units. Preview confirmation validates identity and revision, duplicates, and XML compatibility where applicable before an atomic SQLite write.

See [Import coverage and boundaries](IMPORT_GAPS.md) for format contracts and [Verification](VERIFICATION.md) for the original comparison workflow.

## Native verification

Local verification and CI select the affected platforms with `tools/affected-checks.py`. Module-local check types implement `CheckSuite`; generated registries compose those types without naming individual suites in the runner. View smoke scenarios use `ViewCheckSuite` and a generated registry. The full gate retains the same summary format required by release tooling.

## Import target boundaries

`ImportKit` depends only on `PortfolioCore` and owns contexts, previews, batch models, reconciliation metadata, exact decimal import helpers and layout normalization. `PDFAdapters` depends only on `ImportKit` and `PortfolioCore`; one aggregate target contains the provider folders and shared legacy layout families. `PortfolioIO` composes its generated registry, selection-time reconciliation and XML-safe document application. Its public imports remain available to app and CLI consumers through re-exports.

The registry generator orders local adapter declarations by explicit priority. Adding a provider does not edit dispatch source or the package manifest. Both check runners and app builds reject a stale registry. Native routing goldens cover every public text sample and record full allowed overlaps independently of financial PP expected values.

## Application services and features

The Mac AppModel and iPhone PhoneModel compose the same AppSession and portable feature stores. DocumentSession owns the authoritative document, revision, history, catalog and atomic commits. ReportSettings owns report parameters; OverviewCalculator owns calculation tasks and results. MarketDataState defines discovery and quote update rules; the platform models own their tasks, document stamps and commits. The Mac PPAccountSession and iPhone PhonePPAccountSession use the same PPAuthentication client and Keychain storage. The iPhone presents Safari in the app so the registered local callback listener stays available. FileDialogs owns panels and alerts; a captured DatabaseBackupRequest keeps storage out of the presentation boundary. Document replacement invalidates its stamp before cancelling document-scoped tasks. The scene retains window/process lifecycle responsibility.

BookingsStore, PlanningStore and ImportStore implement their existing operations against DocumentEditing. Other feature State folders contain independently testable drafts, filters and presentation snapshots. AppInterface keeps existing views source-compatible through an observable FeatureModel; it contains forwarding callbacks, not session implementations. New features should not expand this compatibility interface. Services hold a weak interface reference, composition retains services, and observation forwarding uses weak subscriptions.

The package discovers PascalCase Mac feature directories automatically. Bookings, imports, payments and planning expose portable targets under `src/Shared/App/FeatureState`; Mac views and iPhone pages consume them separately. The boundary check rejects peer imports, UI framework imports in State, missing guides, an oversized AppModel and dependencies that cross the platform boundaries. The iPhone folders organize one UI target. UI-private helpers that became shared are named uniquely and retain the same bodies.

DashboardReports was reviewed: it assembles localized widget output, warnings and chart presentation around Core reporting engines. It remains in shared presentation rather than making Core depend on application localization. The existing financial algorithms and PP comparisons are unchanged. Shared dashboard and editor dependencies are extracted by declaration; screens remain owned by their feature.
