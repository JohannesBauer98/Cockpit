# Factory restructuring

The restructuring keeps financial rules and PP interchange behavior unchanged. Each phase has a separate pull request. Machine-readable ownership is in `factory/ownership.json`.

## Phase 1: verification boundaries

Native suites register locally through `CheckSuite`; view scenarios use `ViewCheckSuite`. Their generated registries must be fresh before a build. Native module and exact suite filters reject invalid selections. Pull requests use the ownership matrix; shared infrastructure and high-risk changes run the integrated gate. Main and release tags always use the full gate.

Verified on 7 November 2026 against main `eb38fb89abaa8d2ea92fd1803f2bfde5ac02701b` in a separate local baseline snapshot:

- Native assertions match exactly: 30,727 total (Core 1,340; IO 28,057; Persistence 87; Market data 1,238; Authentication 5; Private 0).
- German view assertions match exactly: 1,707; fresh-install localization 1; English localization and freshness 21.
- Exact Comdirect selection passes 51 assertions; isolated PDF-review scenario passes 9.
- Seven factory tests and seven release-tooling tests pass.
- Release app builds and verifies its ad hoc signature. A visible isolated session creates a database and imports `.local/fixtures/Vermoegen_Example.xml`, then renders the overview.

The local runs do not enable optional OAuth listener, corpus, or private-oracle groups. GitHub Actions could not start a runner because the account reports failed payments or a spending limit; this is separate from local verification.

## Phase 2: manifest-backed reference cases

Moved 3,254 artifacts into 368 domain cases in a dedicated `git mv` commit. Every moved artifact matches the original Git snapshot byte for byte; the synthetic CI XML stays at its public entry point. Manifests and the generated catalog describe logical artifact keys, preserved upstream labels, registered suites, and checksums. Historical evidence is marked historical, including supporting-input-only cases.

The Swift test-support target and independent Python runners resolve cases centrally. The case template and `tools/new.py` create pending work packages. Release checkpoints live in their evidence case and are excluded from their own input hash; filtered native and view suites cannot become full release evidence.

Verified: unchanged 30,727 native assertions, 1,707 German view assertions, 1 fresh-install check and 21 English localization/freshness checks; seven reference-tooling tests, seven factory tests and nine release-tooling tests; signed release app build. Fresh pinned-JAR runs reproduce the synthetic portfolio and Comdirect reference results after relocation. GitHub-hosted execution remains blocked by account billing.

## Phase 3: ImportKit and generated PDF composition

`ImportKit` owns import models, metadata and exact shared parsing helpers; `PDFAdapters` depends only on ImportKit and Core. The adapter tree retains shared legacy layout families inside one aggregate target. PortfolioIO delegates routing and keeps XML mutation validation in document-level application. Provider priorities come directly from the old chain, including Simpel/Sunrise exclusions. The generated registry has 116 entries, with separate Lime Trading and Score Priority identities.

Verified: 37,760 native assertions retain all earlier 30,727 assertions and add 7,033 dispatch checks over 2,344 original text fixtures. The checks freeze input hashes, selected adapters, original relative order and all permitted overlaps. The complete independently regenerated PP 0.90.0 corpus also passes: 2,535 cases, 2,216 matched, 20 skipped, 8 documented corrected and 291 unsupported, with zero value mismatches or accepted-case regressions. Every per-case outcome is identical to the tracked pre-extraction comparison; that artifact remains byte-identical.

The first optional corpus attempt used an outdated local 960-case oracle and correctly failed the accepted-inventory check. Regenerating the full oracle with the pinned JAR resolved the incomplete input; no native financial rule changed.

The 1,707 German view checks, fresh-install check and 21 English localization/freshness checks pass. Nine factory tests, eight case-tooling tests and nine release-tooling tests pass. The release app builds and verifies its ad hoc signature. The integrated visible workflow is exercised again after the app-service extraction. GitHub-hosted execution remains blocked by account billing.

## Phase 4: application services and feature targets

AppModel is a 61-line composition root. DocumentSession, ReportSettings, OverviewCalculator, MarketDataCoordinator, PPAccountSession and FileDialogs own the extracted session responsibilities; BookingsStore, PlanningStore and ImportStore own their feature operations. DocumentReading/DocumentEditing and captured backup requests keep new state independent of the concrete session. AppInterface preserves the observable API for existing screens through callbacks and observation forwarding; it is a compatibility boundary, not a destination for new feature behavior.

Eleven feature targets are discovered from their State/Views directories. They share AppContracts and DesignSystem without peer imports. Shared reporting adapters and editor components were extracted by declaration; the three editor implementations are separate files. Dashboard widget assembly stays in shared presentation because it combines Core results with localized output. LedgerCommands moved byte-for-byte, apart from its now-redundant self import, into Core; Persistence retains API aliases. Translation resource bytes are unchanged in their new AppContracts bundle.

Verified: 1,722 German view assertions retain all earlier 1,707 and add 15 checks of protocol-backed state, stale identity/revision rejection, atomic settings validation, pure security filtering, observation forwarding, captured backup operations, cancelled replacement prompts and document changes during confirmation. The fresh-install check and 21 English localization/freshness checks pass. An actual FactoryProbe feature was scaffolded, discovered by SwiftPM, compiled and run through its exact one-assertion smoke suite without editing AppModel or Package.swift, then removed. Twelve factory tests, eight case-tooling tests and nine release-tooling tests pass. All 3,254 relocated original reference artifacts still match their source snapshot byte for byte.

The final native run passes 40,006 assertions: the unchanged 37,760 default assertions plus 2,244 full PP-corpus assertions and two local OAuth protocol assertions. Core remains 1,340, default IO 35,090, Persistence 87 and Market data 1,238. The corpus retains 2,535 cases, zero mismatches and zero accepted-case regressions. GitHub-hosted execution remains blocked by account billing; local evidence does not claim a hosted run.

The signed release build was exercised visibly in `.local/factory-smoke/Factory Smoke.sqlite`, populated from the required local example: database reopen after relaunch, overview period changes, client/account report scope, dashboard rendering, currency conversion, investment-plan editor cancellation, XML export and undo/redo. The XML output at a distinct path matches the original example byte for byte. After the final service refinement, the rebuilt app was relaunched: cancelling its XML replacement confirmation preserves the portfolio, and the public Baader PDF fixture opens a two-booking review which is cancelled without importing. The final overview remains rendered for manual testing. This visible scope does not include real provider sign-in or a live network update.
