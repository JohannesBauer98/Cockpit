# PDF checks

`Adapters/` mirrors the provider families in `src/Shared/Importers/PDF`. `PDFCorpusChecks.swift` compares transaction and unit results with the recorded reference corpus.

The native runner can execute up to eight adapter suites concurrently, capped
at the active processor count. Keep suites in `Adapters/` independent, with
read-only fixtures and per-test state. The dispatch suite runs separately and
uses the same worker limit across documents. It checks every adapter in
registry order for each document. Use `PP_CHECK_SUITES=io.pdf.dispatch` or
a single adapter suite name to reproduce a failure.
