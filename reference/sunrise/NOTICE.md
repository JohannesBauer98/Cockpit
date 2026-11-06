# Sunrise Securities GmbH

The seven text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/sunrise/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The comparison covers six EUR purchases in two confirmation layouts. As in the original, the distribution notice without a payout creates a dividend booking and a separate tax booking for the same amount. The share count is gross income divided by income per share, rounded to eight decimal places.

The variant `variants/AusschuettungMitAuszahlung.txt` changes the per-share income, capital gains withholding tax (KESt), and payout of the public statement. The original JAR and Swift book the payout with a tax unit and report the separate tax section as skipped. The native test also verifies that contradictory amounts, currencies, or references block the entire statement.
