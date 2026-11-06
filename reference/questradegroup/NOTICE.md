# Questrade

The 13 public statement texts are byte-for-byte copies from Portfolio
Performance 0.90.0 (commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
at name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/questradegroup/.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) applies.

The output of the installed QuestradeGroupPDFExtractor, including checksums,
is in original.pp-0.90.0.json. coverage.json covers each of the 13 statements.

- Ten statements each yield one booking that matches the original.
  The checks cover CAD monthly statements with deposits, purchases, and
  dividends, as well as individual confirmations for a USD purchase and a
  CAD sale. The counterpart uses the selected settlement account in the
  same currency. Trade numbers and distribution record dates are retained
  as notes. When the original provides only a ticker, the ticker serves as
  the display name for the new security.
- Buy03.txt and Buy06.txt are blocked in full. Multiplying quantity by
  price gives a difference of CAD 1.00 and CAD 0.10, respectively, from the
  printed gross amount. The original parser takes the printed net amount
  in both cases.
- Buy07.txt remains blocked in full, as in the original. The open purchase
  outside the transaction table has no unambiguous currency assignment.
- Other monthly statement bookings, USD bookings listed in the monthly
  table, open trades, and confirmations with interest remain protected.
  Active confirmation pages require an unambiguous broker account, and the
  printed totals must reconcile with the detail rows.

The comparison checks extracted text, financial values, counterpart
bookings, XML round trips, and rejection of conflicting details.

~~~sh
python3 tools/oracle/run-pdf.py questradegroup reference/questradegroup/*.txt
~~~
