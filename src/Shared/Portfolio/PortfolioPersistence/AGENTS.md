# PortfolioPersistence agent guide

- Keep multi-step writes atomic. Preserve the expected-revision check, undo and redo semantics, and behavior on rollback.
- Review both opening and restoring files when changing the schema. Maintain coverage for reading earlier databases and rejecting unsupported newer schemas; execute it only when requested.
- Preserve the stored snapshot format and exact financial precision. Store actual portfolio databases under the ignored `.local/` directory during development.
- When explicitly requested, run `PP_CHECK_MODULES=persistence python3 tools/check-native.py` from the repository root.
