# Cetesdirecto

The public statement text was copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/cetesdirecto/`. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the unchanged original comparison. The statement's transaction table and glossary identify COMPSI as a purchase of units in the BONDDIA liquidity fund. The original records those debits as distributions. It also interprets a thousands separator as a decimal point in share counts, the running balance as tax, and the changing transaction reference as a security identifier.

`corrected.upstream.json` compares the same text with the upstream correction. The extractor from the recorded blob was compiled separately with ECJ against the pinned 0.90.0 JAR and run through the oracle. A temporary local copy of the JAR without signature files allowed the separately compiled extractor to load first. The installed JAR remained unchanged for the original comparison. [Upstream correction #6175](https://github.com/portfolio-performance/portfolio/pull/6175)

The native import also reconciles every running MXN balance and assigns tax debits by folio, date, and issuer series. The twelve securities movements and their linked entries produce the printed MXN 0.52 cash increase. Other transaction types block the statement.
