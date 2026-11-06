# Thurgauer Kantonalbank

`Kauf01.txt` is a byte-for-byte copy from the PP 0.90.0 tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/thurgauerkantonalbank/`.
It was authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`ThurgauerKantonalbankPDFExtractor`. `synthetic.pp-0.90.0.json` uses a
derived test statement with a slightly adjusted exchange rate and matching
CHF debit. PP corrects the one-cent difference in CHF gross and appends
the gross unit after taxes and fees. Both files contain checksums for the
input, JAR, and oracle.

Register the extractor to reproduce the output.

```sh
python3 tools/oracle/run-pdf.py thurgauerkantonalbank reference/thurgauerkantonalbank/Kauf01.txt
python3 tools/oracle/run-pdf.py thurgauerkantonalbank reference/thurgauerkantonalbank/synthetic-fx-rounding.txt
```

The documented scope is a percentage-quoted AUD bond purchase settled in
CHF. Vermögen checks nominal value, percentage price, accrued interest,
fees, stamp duty, the AUD total, and the CHF debit. The Swiss Valor number
stays in the WKN field. The importer rejects other currency pairs, trade
types, and inconsistent confirmations. The references contain extracted
text.
