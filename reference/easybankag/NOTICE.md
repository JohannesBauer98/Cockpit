# easybank AG

The 79 public statement texts are byte-for-byte copies from Portfolio Performance
0.90.0 (commit `789cbb149c2d891d9c353dbac467a15f91e5890b`) at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/easybankag/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The Eclipse Public License 1.0 applies. [License](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` contains the output of the installed
`EasyBankAGPDFExtractor` for these texts. The comparison covers 75 importable
statements with 81 bookings.

| Statement group | Texts | Bookings |
| --- | ---: | --- |
| Purchases | 35 | 35 purchases including investment plans, partial executions, a bond purchase, and a USD settlement |
| Sales | 8 | 8 sales including a redemption and a sale of a fractional remainder, plus 4 tax refunds |
| Dividends and income | 25 | 25 distributions including bond interest, plus 2 tax refunds |
| Tax corrections | 3 | 3 tax debits including an offsetting tax credit |
| Settlement account statements | 4 | 3 deposits and 1 account maintenance fee |
| Dividend reversal and corporate actions | 4 | Import blocked, matching the booking errors in the original |

Securities portfolio entries in the settlement account statement require their
corresponding trade confirmations. The preview flags these rows and any balance
discrepancies. For the USD settlement `Kauf35.txt`, the importer checks both
reported currency conversions. It uses the booked amount and the fees converted
by the original and reports the remaining calculation difference.

The checks use extracted text. Other PDF layouts are outside their scope.

```sh
python3 tools/oracle/run-pdf.py easybankag reference/easybankag/*.txt
```
