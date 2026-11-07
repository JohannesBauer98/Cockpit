# Morgan Stanley

The eight public statement texts are byte-for-byte copies from Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/morganstanley/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) applies.

`original.pp-0.90.0.json` contains the output of the installed
`MorganStanleyPDFExtractor`. The result file includes checksums for the
inputs, JAR, and oracle. `coverage.json` lists the verified and blocked
statements individually.

- Seven statements with 17 bookings and three documented omissions match
  the original. The checks cover dividend reinvestment, employee stock
  releases with deliveries at fair market value, sales of withheld shares,
  and withdrawals of the total reported tax. The comparison allows a
  maximum difference of one cent when reconciling the reported rounded
  residual. Nine-character CUSIPs remain in the WKN field.
- The quarterly statement imports cash dividends, withdrawals, and
  withholding tax corrections. Distributions with corresponding
  reinvestments come from the individual confirmation. The importer
  assigns withholding tax on a cash dividend as a unit of the
  distribution. Releases use the corresponding Release Detail Report.
  The quarterly statements contain the issuer name without a ticker
  or CUSIP.
- `AccountSummary01.txt` remains blocked, as in the original. The four
  listed dividends require individual confirmations.

The checks use extracted text and compare counterpart bookings, XML round
trips, and rejection of conflicting details. The verified statements use
a USD account, and securities movements require a portfolio.

```sh
python3 tools/oracle/run-pdf.py morganstanley reference/morganstanley/*.txt
```
