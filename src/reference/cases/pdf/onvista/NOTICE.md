# Onvista original statements and native rules

The 86 statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance tests from tag 0.90.0, commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/onvista/`.

The native implementation derives its rules from `name.abuchen.portfolio/src/name/abuchen/portfolio/datatransfer/pdf/OnvistaPDFExtractor.java` and `ExtrExchangeRate`. Copyright remains with the original authors. EPL-1.0 applies under the accompanying `LICENSE`. The fixtures are public test data. [Original project](https://github.com/portfolio-performance/portfolio)

The reference JSON values were generated using the unmodified installed `name.abuchen.portfolio_0.90.0.jar`. The development harness uses the original classes. The native app runs without Java. Each reference includes byte hashes, UTF-8 replacement decoding details, and the execution time. The original harness for this run is included as a source snapshot.

The inventory includes 67 statements with exact booking matches, three statements with original skip messages and no bookings, and 16 rejected statements. Portfolio Performance marks 14 of the 16 as non-importable. The other two account statements each contain an unlabeled cash row that Portfolio Performance omits. Vermögen rejects these statements in full. The comparison uses extracted text and covers the layouts in this corpus.
