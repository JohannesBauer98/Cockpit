# XTB original reference

`EUR_account_sample.csv` is unchanged from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/xtb/` in the Portfolio Performance 0.90.0 tag (commit `789cbb149c2d891d9c353dbac467a15f91e5890b`). See `LICENSE` and `NOTICE` at the repository root for licensing and copyright. `EUR_ten_column_sample.csv` uses the same transaction values with the original parser's second column order.

`python3 tools/oracle/run-pdf.py xtb-csv reference/xtb-csv/EUR_account_sample.csv` runs the original CSV extractor from the installed 0.90.0 JAR. The native comparison checks dates, types, amounts, shares, notes, identifiers, currencies, and units. The preview shows a notice for the two internally balanced transfer pairs.
