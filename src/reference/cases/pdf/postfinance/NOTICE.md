# PostFinance AG

The 32 statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/postfinance/` and are available under the accompanying EPL-1.0. The expected values come from the installed original JAR. The included version of the oracle driver also reads the symbol of the security created by the original.

For 27 public statements, 64 bookings match the original. The checks cover ten securities trade confirmations, one BTC purchase, five income statements, two payment notices, three fee statements, four interest summaries, and two complete CHF account statements. Trade comparisons include foreign exchange rates, taxes, fees, and counterpart bookings. For older CHF settlements in foreign currency, the gross unit follows the reconciled net amount and converted deductions. The difference from the value calculated with the printed exchange rate is at most five Swiss cents.

`Kontoauszug05MitTwintKauf.txt` imports the original 27 cash bookings, including TWINT and card payments, and folds the wrapped zero-interest period without creating a zero transaction. The fresh original-JAR result is recorded in `account-mixed.pp-0.90.0.json`. Three fund distribution/subscription cash rows have explicit ISIN blocks but lack the complete separate securities confirmations. Like PP, the importer does not book them from the account statement. It includes all three in the intermediate balances, closing balance and printed credit/debit totals, then discloses their net CHF -100.37 in the preview. Importing only this account statement changes CHF 7,999.42 to CHF 5,881.04; the separate securities confirmations must supply the remaining movement to reach the printed CHF 5,780.67. No securities or provisional trades are invented. Mutated cash, identity, period and total fields are rejected atomically.

Five public account statements are blocked in full.

- `Kontoauszug01.txt`, `Kontoauszug04.txt`, and `Kontoauszug06.txt` each contain only the first of several indicated pages.
- `Kontoauszug03.txt` contains booking amounts that conflict with the printed intermediate balance.
- `Kontoauszug7MitPFPay.txt` ends without a printed closing balance.

Synthetically completed Google Pay and PF Pay statements and a reconciled TWINT check compare card bookings separately with the original values.
