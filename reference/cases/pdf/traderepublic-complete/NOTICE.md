# Trade Republic complete public fixture inventory

All 248 text fixtures in `fixtures/` are byte-for-byte copies from Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/traderepublic/`.

The original authors retain copyright under EPL-1.0. See `LICENSE`. The corpus contains public fixtures. The native rules derive from `TradeRepublicPDFExtractor.java` in the same version. [Upstream project](https://github.com/portfolio-performance/portfolio)

`original.pp-0.90.0.json` records execution of all 248 original cases with the unmodified installed JAR. The development harness is `oracle/PdfOracle.java`. SHA-256 checksums identify the input bytes, JAR, harness, and compiler. UTF-8 uses replacement decoding as in the original test loader. After setting up the repository, run `python3 reference/traderepublic-complete/oracle/run-oracle.py` to reproduce the results. The run uses the original fallback without an accessible CoinGecko catalog. Crypto confirmations are therefore compared using the printed ticker and without a configured quote source.

`inventory.json` distinguishes 188 financial matches, five visible original skips, 47 protected original errors, four document contradictions, and four cases requiring reversal matching. `baseline-support.json` records the regression expectation and 119 previously accepted files. The native parser uses document content independently of filenames or fixture hashes.

The comparison verifies all 244 transactions, including ordered units, zero values, FX, security identity, notes, and ex-dates. XML round trips also verify account and portfolio assignments and paired transactions. Three older Spanish layouts contain trailing whitespace in the original security name. XML import already trims it.

Account statements import documented cash movements. Any included security trades require their individual confirmations. The English statement `AccountStatementSummary01` remains fully blocked because the original withdrawal contradicts the printed balance increase. Protected statements produce no transactions, securities, or skipped items. [Per-statement comparison](../native-traderepublic-complete.comparison.json)
