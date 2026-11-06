# Score Priority

The four public text statements are byte-for-byte copies from Portfolio
Performance 0.90.0 (commit `789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/scorepriorityinc/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output and checksums from the installed
`ScorePriorityIncPDFExtractor`. Three statements contain a total of 25
transactions checked against the original. The comparison covers purchases and
sales, cash dividends and allocations, withholding taxes, incoming transfers,
and credit interest. Continuation pages must belong to the same account and
statement period and have consecutive page numbers. The separately listed
unsettled order in `AccountStatement02.txt` is outside the activity table.
Transactions use a USD settlement account and a securities portfolio for
security movements.

In `AccountStatement01.txt`, the two returns of capital for the same CUSIP on
the same day exactly offset each other. As in the original, they produce no
transaction. A return of capital without an unambiguous counterpart blocks the
entire statement.

`AccountStatement04.txt` is rejected in full. The original marks the spin-off
fee with the shortened CUSIP 09609 as erroneous. The separately labeled
derived statement under `derived/` removes only that row. It verifies eight
more transactions against the original JAR, including no-value deliveries and
the spin-off fee with the full CUSIP.

~~~sh
python3 tools/oracle/run-pdf.py scorepriorityinc reference/scorepriorityinc/*.txt
python3 tools/oracle/run-pdf.py scorepriorityinc reference/scorepriorityinc/derived/*.txt
~~~
