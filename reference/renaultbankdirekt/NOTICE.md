# Renault Bank direkt

The 13 text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/renaultbankdirekt/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The check covers deposits, withdrawals, interest, and interest settlements in three account statement layouts. As in the original, the adapter uses the booking date because the stated value date can be invalid, such as February 30. In the running-balance layout, the adapter records taxes as tax units when they can be assigned unambiguously to interest credits.

Three original statements remain blocked. In `Kontoauszug06.txt`, the running balances do not reconcile with the transactions. The derived variant `KontoauszugBonusUndSteuer.txt` corrects only the balances and verifies four matching transactions. In `Kontoauszug10.txt`, the original records the same reversal as both a withdrawal and a failed interest correction. In `Kontoauszug13.txt`, the original charges EUR 0.72 in tax twice, once as withdrawals and once in net interest.
