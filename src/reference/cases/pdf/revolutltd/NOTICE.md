# Revolut

The five text statements are byte-for-byte copies of public Portfolio Performance
0.90.0 tests (commit `789cbb149c2d891d9c353dbac467a15f91e5890b`) from
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/revolutltd/`.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains the comparison with the installed
`RevolutLtdPDFExtractor`. Coverage includes the older USD account statement,
modern account statements with purchases, sales, dividends, deposits and a
robo-management fee, and the purchase confirmation with a settlement amount.
The preview reports discrepancies between the stated cash balances and
transactions in the modern statements. In the older statement, the booking
amount matches the stated account debit. That statement leaves the difference
from the execution price unexplained.

The older sale confirmation gives only a per-share price. The original JAR
books that price as the total amount. The native importer rejects the document
in full.
