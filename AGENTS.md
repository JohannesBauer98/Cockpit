# Portfolio Workbench

Build a standalone native macOS application in Swift and SwiftUI. The user explicitly stopped the web rewrite and wants only the native Mac app as the final deliverable. The old prototype is archived under work/web-prototype for internal reference. SQLite is authoritative; Portfolio Performance 0.90.0 XML is the interchange format. The user's former encrypted portfolio file and iCloud path are excluded entirely.

The user authorized autonomous implementation, local computer use, starting Portfolio Performance, and parallel agents. Use the available concurrency limit. Do not seek routine confirmations. Never claim full parity without recorded comparisons.

## Coordination
- Shared checkout: own only your assigned files; coordinate contracts before changing them.
- Root owns native/Package.swift, PortfolioPersistence, PortfolioMarketData, AppModel, app entry, build tooling and integration.
- Domain agent owns native/Sources/PortfolioCore, its tests and CoreChecks/PrivateCoreChecks.
- UI agent owns native/Sources/VermoegenApp/Views.
- Verification agent owns native/Sources/PortfolioIO, its checks, factory, docs, reference and tools/oracle.
- Keep real XML and databases out of Git; use .local for private artifacts and work for scratch.

## Engineering
- English identifiers, German user interface and developer documentation.
- All financial persisted values use strings or scaled integers, never implicit floating-point storage.
- Preserve PP metadata and references during XML exchange; warn or reject unsupported transformations.
- Tests must exercise business invariants and independent PP reference values.
- No stub may present itself as an implemented feature. Report incomplete capabilities explicitly.
- Build using the locally available macOS 26.5 SDK. The CLT-only installation lacks XCTest and the newer SwiftUI State macro plugin; native/Checks is the executable assertion suite, with optional XCTest source retained for full Xcode.
- Compare against the pinned source archive work/pp-0.90.0 (commit 789cbb149c2d891d9c353dbac467a15f91e5890b) and genuine installed PP 0.90.0 JAR oracle.
- Finish with relevant native checks and an actual .app build and UI test. Keep factory coverage truthful.
