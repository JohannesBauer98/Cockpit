# PostFinance AG

The 32 statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/postfinance/` and are available under the accompanying EPL-1.0. The expected values come from the installed original JAR. The included version of the oracle driver also reads the symbol of the security created by the original.

For 26 public statements, 37 bookings match the original. The checks cover ten securities trade confirmations, one BTC purchase, five income statements, two payment notices, three fee statements, four interest summaries, and one complete CHF account statement. Trade comparisons include foreign exchange rates, taxes, fees, and counterpart bookings. For older CHF settlements in foreign currency, the gross unit follows the reconciled net amount and converted deductions. The difference from the value calculated with the printed exchange rate is at most five Swiss cents.

Six public account statements are blocked in full.

- `Kontoauszug01.txt`, `Kontoauszug04.txt`, and `Kontoauszug06.txt` each contain only the first of several indicated pages.
- `Kontoauszug03.txt` contains booking amounts that conflict with the printed intermediate balance.
- `Kontoauszug05MitTwintKauf.txt` contains fund distributions and subscriptions without a security assignment. The original omits these amounts from its booking output.
- `Kontoauszug7MitPFPay.txt` ends without a printed closing balance.

Synthetically completed Google Pay and PF Pay statements and a reconciled TWINT check compare card bookings separately with the original values.
