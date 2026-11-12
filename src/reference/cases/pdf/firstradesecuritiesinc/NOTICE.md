# Firstrade Securities Inc.

The three statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/firstradesecuritiesinc/` and are available under the accompanying EPL-1.0.

The expected values come from the installed PP 0.90.0 JAR. The three documents cover an ETF purchase, a stock short sale, and an option sale. Like PP, Vermögen uses the value date as the booking date. The CUSIP or option identifier appears in the WKN field. If a stock with the same symbol already exists, the option gets a separate security entry based on its contract identifier.
