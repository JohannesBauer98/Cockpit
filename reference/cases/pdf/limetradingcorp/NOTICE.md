# Lime Trading

The two public statement texts are byte-for-byte copies from Portfolio
Performance 0.90.0 (commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
at name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/limetradingcorp/.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) applies.

The output of the installed LimeTradingCorpPDFExtractor, including checksums,
is in original.pp-0.90.0.json. The two public statements yield a combined
17 matching bookings. The checks cover securities purchases and sales,
cash dividends and partnership distributions with withholding tax,
period-end tax refunds, deposits by wire transfer, and credit interest.
The original uses the WKN field for the nine-character CUSIP. Purchases and
sales use the printed net settlement amount. The importer uses the market
price as a plausibility check.

The separately marked derived statement under derived/ uses layouts
documented in the pinned original source to check a delivery with no
stated value, a spin-off fee, and a cash allocation. The three bookings
match the same original JAR. The statement is part of the additional
native check.

Bookings come from the clearly delimited activity table. The second
public example has different anonymized account numbers on its summary
pages. The importer uses the sole activity page, with its own account
number and statement period. Ambiguous activity sections, unrecognized
bookings, and withholding taxes that lack the same CUSIP and date as the
corresponding distribution block the entire statement. The bookings use
a USD settlement account, and securities movements require a portfolio.

~~~sh
python3 tools/oracle/run-pdf.py limetradingcorp reference/limetradingcorp/*.txt
python3 tools/oracle/run-pdf.py limetradingcorp reference/limetradingcorp/derived/JournalLayouts.txt
~~~
