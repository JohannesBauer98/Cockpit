# PDF adapters

Own provider parsing and preview reconciliation. Depend only on ImportKit and PortfolioCore. Keep provider helpers beside the provider; shared layout families remain together in the aggregate target. No adapter may import IO, persistence, market data or the app.

Add a local `PDFAdapter` type with a unique ID and priority, then run `python3 tools/generate-pdf-registry.py`. Dispatch priority is observable behavior: preserve the existing order and explicit exclusions. Use an unused priority gap before the final fallback. Add a focused suite and a case with independent PP 0.90.0 results.

Run `PP_CHECK_SUITES=io.pdf.<suite> python3 tools/check-native.py`, then the complete IO checks and dispatch golden. Complete when routing, overlaps, financial outputs and unsupported-document behavior remain unchanged.
