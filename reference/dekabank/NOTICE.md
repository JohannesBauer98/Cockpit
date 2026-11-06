# DekaBank

The 53 public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/dekabank/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `DekaBankPDFExtractor`. It includes checksums for the inputs, JAR, and oracle. `coverage.json` distinguishes fully matched statements from statements blocked in full.

- Twenty-six daily statements with 105 transactions match the original. They cover purchases, sales, direct debits, exchanges, distributions, reinvestments, taxes, the front-end load calculated from the printed unit price, and a foreign-currency exchange with a documented gross amount. Daily statement 26 contains seven outbound deliveries without a valued cost basis that the original reports as unimportable. The entire statement remains blocked.
- Eight quarterly and annual reports with 91 transactions match the original. They cover purchases, sales, direct debits, subsidy payments and clawbacks, tax refunds as valued inbound deliveries, custody fees with and without sales of shares, and distributions with reinvestment in a single portfolio when the holdings reconcile.
- Eighteen other quarterly and annual reports remain blocked. They include reversals, historical retained earnings and tax rows, inconsistent custody fee information, complex pension contracts, and documents where share movements, security, or transaction type cannot be resolved.

Verified documents use a EUR account and, for securities transactions, a securities portfolio. The comparison uses extracted text and checks transactions, XML round trips, and rejection on error.

```sh
python3 tools/oracle/run-pdf.py dekabank reference/dekabank/*.txt
```
