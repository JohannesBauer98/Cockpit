# PortfolioCore agent guide

- Add calculations in the folder listed in [README.md](README.md). Keep SwiftUI, SQLite, and network access in their owning targets.
- Use the existing Decimal helpers and respect each quantity's precision. Preserve identifiers and Codable keys used by saved documents and PP XML.
- Keep report materializations ephemeral. A scoped or weighted report must never write its calculation document back to the ledger.
- Run `PP_CHECK_MODULES=core python3 tools/check-native.py` from the repository root. Verify financial behavior changes against the pinned Portfolio Performance release and record the scope of the comparison.
