# Sutor Bank and justTRADE

The 33 public text statements are byte-for-byte copies from Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/sutorbankgmbh/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`SutorBankGmbHPDFExtractor`. The results contain checksums for the inputs, JAR,
and oracle. The comparison supplies local CoinGecko metadata for Bitcoin and
Stellar to the original extractor.

- 29 statements with 239 transactions match the original. The comparison covers
  securities and crypto trading, consolidated settlement, maturity, dividends,
  advance lump-sum tax, tax adjustments, and nine securities portfolio report
  layouts. The reports include reallocations, sales to cover fees, deposits
  and withdrawals, distributions, taxes, fees, and a fee refund. The older
  portfolio report names securities without identifiers. The portfolio reports
  use EUR transaction amounts even when the stated price is in a foreign currency.
- Four statements with six positions the original cannot import remain fully
  blocked. They cover a trade reversal, unvalued securities transfers, a change
  in share capital, and an acquisition. `coverage.json` lists each verified and
  blocked statement.

The comparison uses extracted text and checks transactions, XML round trips,
and rejection cases. It uses a EUR account and, for trades, a securities
portfolio.

```sh
python3 tools/oracle/run-pdf.py sutorbankgmbh reference/sutorbankgmbh/*.txt
```
