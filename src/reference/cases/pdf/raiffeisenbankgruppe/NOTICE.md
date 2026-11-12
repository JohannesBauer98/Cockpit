# Raiffeisenbank Bankgruppe

The 49 text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/raiffeisenbankgruppe/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The native check compares 41 public statements containing 58 original transactions. It covers 16 purchase and sale confirmations, including fund subscriptions and redemptions, 17 income statements, including fund tax debits, one Swiss custody fee, two securities portfolio statements, and five reconciled EUR account statements. For foreign currency it compares the gross value and the ordered fee and tax units. For security and tax transactions shown only as summary rows in a securities portfolio statement, the preview refers to the individual confirmation, as does the original.

Eight public statements are rejected in full.

- `FreierErhalt01.txt`, `FreierErhalt02.txt`, and `Umtausch01.txt` contain a reversal, a securities movement rejected by the original, or a split. PP 0.90.0 reports errors or skipped items for these statements.
- `Kontoauszug01.txt` contains a dividend without an unambiguous security and a mixed overdraft closing entry.
- `Kontoauszug02.txt` and `Kontoauszug07.txt` cannot be fully reconciled with their printed opening and closing balances.
- `Kontoauszug08.txt` contains pages 1 and 4 of a four-page statement.
- `Kontoauszug09.txt` shows different account numbers on its two pages.

Two synthetic variants also compare card transactions and tax refunds with the original JAR. The check standardizes page numbering or the account number and preserves the transaction rows.
