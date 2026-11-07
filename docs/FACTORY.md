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
