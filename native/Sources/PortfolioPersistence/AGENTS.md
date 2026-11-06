# PortfolioPersistence agent guide

- Keep multi-step writes atomic. Preserve the expected-revision check, undo and redo semantics, and behavior on rollback.
- Review both opening and restoring files when changing the schema. Verify that databases from earlier versions remain readable and that the current version refuses unsupported newer schemas.
- Preserve the stored snapshot format and exact financial precision. Store actual portfolio databases under the ignored `.local/` directory during development.
- Run `python3 tools/prepare-example.py` and `PP_CHECK_MODULES=persistence python3 tools/check-native.py` from the repository root.
