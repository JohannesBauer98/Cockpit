# Banque Pictet & Cie SA

The six public statement texts are byte-for-byte copies from the Portfolio
Performance 0.90.0 snapshot at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/pictetciegruppesa/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The Eclipse Public License 1.0 applies. [License](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` contains the output of the installed
`PictetCieGruppeSAPDFExtractor`. The comparison covers all six bookings.
They include four purchases, one of which is a percentage-quoted
subscription, one sale, and one ordinary dividend. The comparison covers
tax and fee types, the transaction reference, and merged text columns
in the statements.

Trades use the order time, as in the original. The dividend uses the
booking date and retains the ex-date. Two checks derived from
`Kauf02.txt` verify conversion of midnight and noon with the original JAR.

The references use extracted text for GBP and USD bookings. Other
statement layouts, foreign currency conversions, and accrued interest
handling that differs from the statement are outside these checks.

```sh
python3 tools/oracle/run-pdf.py pictetciegruppesa reference/pictetciegruppesa/*.txt
```
