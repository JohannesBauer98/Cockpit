# St.Galler Kantonalbank AG

The eight text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/stgallerkantonalbank/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The check covers three purchases, two sales, and three cash distributions. For trades, partial execution share counts must exactly match the confirmation. For the gross amount, a rounding difference of up to 0.01 in the trading currency is allowed between individual prices and the aggregate price. As in the original, the transaction time comes from the first execution line.

The distribution comparison covers ex-dates, withholding tax, additional tax retention, and the inverse EUR/USD exchange rate. As in the original, the ADR statement uses the stated gross amount because the per-share rate has a different basis. An additional run with an existing EUR security confirms the local tax unit and ISIN reuse.
