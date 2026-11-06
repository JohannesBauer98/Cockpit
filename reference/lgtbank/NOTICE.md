# LGT Bank AG

The 13 public statement texts are byte-for-byte copies from the Portfolio
Performance 0.90.0 snapshot at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/lgtbank/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The Eclipse Public License 1.0 applies. [License](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` contains the output of the installed
`LGTBankPDFExtractor`. The comparison covers 13 bookings from five purchases
including a NAV subscription, three sales, and five cash distributions.
The documents cover CHF, DKK, EUR, and USD, Swiss number formats, order
numbers, Valor identifiers, and tax and fee types.

Two additional original comparisons in `variants.pp-0.90.0.json` check
importing the same ISIN from a trade and a cash distribution in both orders.
The existing security retains its identifier when the second statement
uses a Valor in place of a WKN or a WKN in place of a Valor. An execution
attachment with a different order number produces no additional booking.

The references use extracted text. Further statement layouts and
currency conversions are outside the scope of these checks.

```sh
python3 tools/oracle/run-pdf.py lgtbank reference/lgtbank/*.txt
python3 tools/oracle/run-pdf.py lgtbank --combine reference/lgtbank/Kauf03.txt reference/lgtbank/Dividende05.txt
```
