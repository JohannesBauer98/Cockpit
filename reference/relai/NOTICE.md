# Relai

`fixtures/Buy01.txt` is a byte-for-byte copy of a public Portfolio Performance 0.90.0 test at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. It comes from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/relai/` and is covered by the accompanying EPL-1.0. The EUR file with a zero fee is a derived synthetic test statement.

The expected values come from the installed PP 0.90.0 JAR. Like the original test, the oracle runner uses a local Bitcoin catalog entry with the original CoinGecko model. It runs offline.

The comparison covers BTC purchases with a CHF or EUR amount, an ordered fee unit, and CoinGecko metadata. Sales, foreign-currency units, and ambiguous table rows block import.
