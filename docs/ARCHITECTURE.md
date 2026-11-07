# Architecture

Vermögen is a SwiftUI macOS application with one active local SQLite database per app session. Portfolio Performance (PP) XML is its interchange format. The app links the native Swift package and Apple system frameworks. Python and Java are development tools.

## Dependency boundaries

```mermaid
flowchart LR
    Launcher[VermoegenLauncher] --> UI[SwiftUI features]
    UI --> State[AppModel]
    State --> Core[PortfolioCore]
    State --> IO[PortfolioIO]
    State --> Store[PortfolioPersistence]
    State --> Market[PortfolioMarketData]
    IO --> Core
    Store --> Core
    Market --> Core
    Store --> SQLite[(Local SQLite)]
    Market --> HTTP[URLSession]
    Market --> Keys[macOS Keychain]
```

| Swift target | Owns |
| --- | --- |
| `PortfolioCore` | Codable and Sendable portfolio models, valuation, cost basis, performance, payments, plans, and other domain rules |
| `PortfolioIO` | XML reference graphs, CSV mappings, document parsing, and non-persisted import previews |
| `PortfolioPersistence` | SQLite schema, migrations, atomic writes, undo and redo, and standalone backups |
| `PortfolioMarketData` | Quote, search, dividend, and exchange-rate providers, bounded transport, OAuth, and credential storage |
| `VermoegenApp` | App state and session lifecycle, navigation, SwiftUI features, and file dialogs |
| `VermoegenLauncher` | Thin executable entry point into the application module |
| `PortfolioCLI` | Developer entry points for native workflows and provider probes |
| `PortfolioChecks` | Executable native checks for the domain and adapter targets |
| `PortfolioViewChecks` | Headless checks that import the same app module as the launcher |

Keep domain rules in Core. Adapters translate at their own boundaries. The app composes those adapters, resolves current entity IDs, and owns the UI lifecycle. Keep calculations outside SwiftUI views and inject dependencies for checks that exercise application state.

## Storage and numeric contracts

- Use `Decimal`, exact decimal strings, or scaled integers for financial values. PP scales money by 10² and shares and quotes by 10⁸. Floating-point values are used for derived statistics and charts, and at provider boundaries where an original comparison establishes the conversion and rounding rule.
- The file catalog stores paths, names, and open timestamps. SQLite owns the portfolio. Open existing databases with validation before writing. Create new databases exclusively and provide separate output paths for backups and exports.
- Active SQLite files use WAL. Snapshots at or above 1 KiB are stored in a versioned LZFSE container. Older uncompressed snapshots remain readable. Undo and redo retain up to 30 states. A backup is a standalone database with DELETE journaling.
- An asynchronous result must match the originating project and revision before it can be applied. Reload failures and project or report-scope changes invalidate outstanding work. File replacement and restore bind their confirmation to the original project state.

## XML and legacy data

PP 0.90.0 uses XML format version 70. Import resolves relative and ID-based references. Export writes definitions in reading order, rebuilds references, and checks the model against a native re-import. Preserve unknown elements, attributes, comments, and processing instructions. Reject edits whose reference targets or text boundaries cannot be preserved. An unedited document can be exported byte for byte.

Hydrate only metadata missing from older snapshots, including known attributes, groups, quote details, or chart profiles. The exact hydration rule depends on the versioned field. An explicitly empty value or a deliberate deletion remains authoritative. Embedded XML supplies preservation metadata while SQLite supplies current values and transactions.

Preserve the distinction between a missing chart configuration and an explicitly empty one. Interpret known series and styles from their original wire values, protect unknown values, and check reference integrity and XML compatibility before committing a profile edit. Separate native metadata preservation from what the PP 0.90.0 loader accepts.

## Reporting

`ReportScopeSelection` stores a scope ID. `preparePortfolioReport` resolves that ID against the current authoritative document. A weighted group applies its weights to the constituent data before calculating combined returns. Keep account and securities portfolio weights distinct in SQLite. PP XML stores group targets as bare IDs, so overlapping account and portfolio IDs can make a group unrepresentable.

Dashboards use a materialized report document. Scope-specific widget data stays within that context and benchmarks can still use external quotes. Never persist or export a materialized or weighted report document. Resolve a transaction ID against the current `AppModel.document` when opening an editor.

Treat unknown FX rates or valuation gaps as missing values. A cumulative chart must stop presenting a complete series after an unvalued movement. Opening-day details for payment charts are calculated separately from the performance anchor. Chart display rules stay separate from stored values.

## Preview and commit

Parse each input into a preview. Validate selected accounts, portfolios, and securities by type and ID. The preview can show warnings, protected variants, explicit skips, and source-file IDs. A preview error blocks the selected commit.

For PDF batches, share the security context across successful parses and keep each individual preview immutable. Assemble the selected files afresh when selection changes. Selected bookings may still refer to a security introduced by a deselected file. Perform bank-specific reconciliation after selection and preserve both file IDs for merged results. Reject ambiguous matches before applying duplicate detection and committing one undoable change.

CSV preview applies each complete row to a temporary candidate. Failed rows leave the candidate unchanged and errors remain visible at batch level. Trade pairs share a `crossEntryId`. Their account side has zero shares and empty units. Preview confirmation validates identity and revision, duplicates, and XML compatibility where applicable before an atomic SQLite write.

See [Import coverage and boundaries](IMPORT_GAPS.md) for format contracts and [Verification](VERIFICATION.md) for the original comparison workflow.

## Factory verification boundary

`factory/ownership.json` is the path-to-module contract used by `tools/affected-checks.py` and the CI plan job. Module-local check types implement `CheckSuite`; generated registries compose those types without naming individual suites in the runner. View smoke scenarios use `ViewCheckSuite` and a generated registry. The full gate retains the same summary format required by release tooling.

## Import target boundaries

`ImportKit` depends only on `PortfolioCore` and owns contexts, previews, batch models, reconciliation metadata, exact decimal import helpers and layout normalization. `PDFAdapters` depends only on `ImportKit` and `PortfolioCore`; one aggregate target contains the provider folders and shared legacy layout families. `PortfolioIO` composes its generated registry, selection-time reconciliation and XML-safe document application. Its public imports remain available to app and CLI consumers through re-exports.

The registry generator orders local adapter declarations by explicit priority. Adding a provider does not edit dispatch source or the package manifest. Both check runners and app builds reject a stale registry. Native routing goldens cover every public text sample and record full allowed overlaps independently of financial PP expected values.
