# Charles Schwab & Co., Inc.

The public text statement is a byte-for-byte copy from Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/schwab/`.
It was authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

The original files ending in `.pp-0.90.0.json` come from runs with the installed
JAR and `SchwabPDFExtractor`. The synthetic statement under `probes/` verifies
multiple ADR fees on the same booking date for the same ticker.

The comparison covers USD purchases including a reinvestment, dividends, booking
dates from multipage statements, and ADR dividend fees. The native transactions
are reconciled against the statement's closing total. Purchases record the share
count. Dividends in this layout have no share count. The security is matched by
ticker and name. The references use extracted text.

Register the adapter and enable ticker output in the oracle to reproduce the
original output.

```sh
python3 tools/oracle/run-pdf.py schwab reference/schwab/*.txt
python3 tools/oracle/run-pdf.py schwab reference/schwab/probes/*.txt
```
