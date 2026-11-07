# Zürcher Kantonalbank

The twelve text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/zuercherkantonalbank/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The comparison covers six purchases, two sales, and four income statements. It also checks fund issuance and frankly subscriptions, Valor identifiers without an ISIN, ex-dates, tax and fee unit ordering, foreign-currency amounts, and paired transactions. For the USD credit, the booking amount remains in USD as in the original. The subsequent rate belongs to the tax information. The importer reuses existing funds with an unambiguous Valor identifier.

The native check rejects statements with inconsistent net, price, or table amounts in full. The tabular frankly variant covers one unambiguously reconciled subscription position per document.
