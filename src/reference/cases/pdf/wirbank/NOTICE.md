# WIR Bank Genossenschaft

The 50 text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/wirbank/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The comparison covers 48 transactions from 50 public statements in German, English, and French. It checks 13 purchases, five sales, six dividends, nine tax refunds, five deposits, six interest transactions, and four fee debits. This includes VIAC Invest, pillar 3a, and the documented Terzo layouts. The original tests for 15 existing CHF securities are included as additional JAR comparisons.

The importer rejects `DividendeStorno01.txt` in full. The original marks the transaction as erroneous. As in the original, `Gebuehren03_English.txt` is reported as skipped with a date, currency, and zero amount.

For `Kauf01.txt`, the adapter follows the original by adjusting the printed converted gross by one cent based on the net amount and stated stamp duty. The remaining amounts follow the printed statement. In some statements, the stated gross differs from the printed share price multiplied by the share count. The parser checks gross against deductions, net, and the exchange rate where applicable.
