# Quirin Privatbank AG

The 30 public statement texts are byte-for-byte copies from the Portfolio
Performance 0.90.0 snapshot at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/quirinbankag/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The Eclipse Public License 1.0 applies. [License](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` contains the output of the installed
`QuirinBankAGPDFExtractor`. The Swift check compares all 120 bookings.

| Statement group | Texts | Bookings |
| --- | ---: | --- |
| Purchases and sales | 10 | 10 trades and one tax credit |
| Income statements | 5 | 5 distributions including foreign currency |
| Advance lump-sum taxes | 2 | 2 tax debits |
| Account statements | 12 | 83 deposits, withdrawals, fees, rebates, taxes, tax credits, and interest bookings |
| Quarterly report | 1 | 19 securities transactions |

For securities transactions, securities-related taxes, and unrecognized
cash movements, the account statement points to individual confirmations
or manual review. The preview flags balance discrepancies and multiple
account identifiers. The quarterly report imports trades without
aggregated costs. An amount in the fees and taxes column means the trade
requires its individual confirmation. A check derived from the quarterly
report also confirms this behavior in the original JAR.

Two historical purchase confirmations retain the original values for the
net amount and cost units. The preview reports a fee discrepancy in one
case and VAT included in the net amount in the other. The checks use
extracted text. Other PDF layouts are outside their scope.

```sh
python3 tools/oracle/run-pdf.py quirinbankag reference/quirinbankag/*.txt
```
