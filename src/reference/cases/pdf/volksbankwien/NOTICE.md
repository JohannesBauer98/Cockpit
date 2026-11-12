# Volksbank Wien

`Kauf01.txt` and `Dividende01.txt` are byte-for-byte copies from the
PP 0.90.0 tag (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/volksbankwien/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`VolksbankWienPDFExtractor` for both public test files.
`synthetic.pp-0.90.0.json` uses a derived dividend with a credit and
two withheld taxes. Both files contain checksums for the inputs, JAR,
and oracle. Register the extractor to reproduce the output.

```sh
python3 tools/oracle/run-pdf.py volksbankwien reference/volksbankwien/Kauf01.txt reference/volksbankwien/Dividende01.txt
python3 tools/oracle/run-pdf.py volksbankwien reference/volksbankwien/synthetic-positive-dividend.txt
```

The documented scope covers a EUR standing-order purchase with fund purchase
fees, dividends with ex-dates, and the separate tax transaction for a dividend
debit. Vermögen reconciles share count and price, gross, fees, taxes, and the
printed settlement account amount. Other trade types, foreign currency, and
reversals remain outside the verified scope. The references contain extracted
text.
