# Hello Bank

The 13 public statement texts are byte-for-byte copies from Portfolio
Performance 0.90.0 (commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
at name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/hellobank/.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) applies.

The output of the installed HelloBankPDFExtractor, including checksums,
is in original.pp-0.90.0.json. Twelve public statements yield twelve
bookings matched against the original. The checks cover purchases,
purchases by standing order, sales, dividends with ex-dates, and free
deliveries with a tax cost basis. Securities settlements use a EUR
settlement account. Foreign currency cases include NOK, USD, GBP, and AUD.
The statement with repeated USD/EUR conversions in Dividende04.txt checks
intermediate amounts with a one-cent rounding tolerance. Printed net,
gross, fee, and tax amounts must reconcile to the cent.

Dividende05.txt remains blocked. The statement shows an exchange rate
dated 30 December 2019 and a value date of 15 May 2017. The footer
also shows a different exchange rate dated 12 May 2017. The separately
marked derived check under derived/ aligns the settlement date, rate
reference, and informational tax section with the original value date
and the printed income amounts. It confirms the income variant with
the same original JAR.

~~~sh
python3 tools/oracle/run-pdf.py hellobank reference/hellobank/*.txt
python3 tools/oracle/run-pdf.py hellobank reference/hellobank/derived/*.txt
~~~
