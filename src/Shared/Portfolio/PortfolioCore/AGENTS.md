# PortfolioCore agent guide

- Add calculations in the folder listed in [README.md](README.md). Keep SwiftUI, SQLite, and network access in their owning targets.
- Use the existing Decimal helpers and respect each quantity's precision. Preserve identifiers and Codable keys used by saved documents and PP XML.
- Keep report materializations ephemeral. A scoped or weighted report must never write its calculation document back to the ledger.
- Manual verification: `PP_CHECK_MODULES=core python3 tools/check-native.py`. Consult the pinned Portfolio Performance source and existing independent results for financial changes. Execute checks or new oracle comparisons only when requested, and report pending comparisons separately.
