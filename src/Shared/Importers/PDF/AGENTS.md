# PDF adapters

Own provider parsing and preview reconciliation. Depend only on ImportKit and PortfolioCore. Keep provider helpers beside the provider; shared layout families remain together in the aggregate target. No adapter may import IO, persistence, market data or the app.

Add a local `PDFAdapter` type with a unique ID and priority, then run `python3 tools/generate-pdf-registry.py`. Dispatch priority is observable behavior: preserve the existing order and explicit exclusions. Use an unused priority gap before the final fallback. Add a focused suite and reuse independent PP 0.90.0 results where available. Record missing reference comparisons as pending; execute the oracle only when requested.

Manual verification options are `PP_CHECK_SUITES=io.pdf.<suite> python3 tools/check-native.py`, complete IO checks, and the dispatch golden. Execute only the requested scope. Preserve coverage for routing, overlaps, financial outputs, and unsupported-document behavior without making test execution an implementation requirement.
