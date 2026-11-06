# Trading 212

The three activity statements are byte-for-byte copies of public text
statements from Portfolio Performance 0.90.0 (commit
`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/trading212/`.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`Trading212PDFExtractor`. The comparison checks all 50 transactions,
including executions, withholding taxes, standalone tax refunds, interest,
deposits, and card purchases. The third statement also contains six rows for
currency conversions and zero fees. The preview flags those rows for separate
reconciliation.

The verified trades use the same currency for the instrument and settlement,
an exchange rate of one, and empty fee columns. There are no public
transaction fixtures for dividends or CFD bookings.
