# Findependent AG

The 23 statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/findependentag/` and are available under the accompanying EPL-1.0. The expected values come from the installed original JAR.

The checks cover twelve purchases, three sales, two income distributions, three credits including a welcome bonus, two fee debits, and one fee refund. They also compare CHF and foreign currency amounts, levies, exchange rate markups, counterpart bookings, and nine cases with an existing CHF-denominated security. An explicitly printed zero fee remains a fee unit, as in the original.

`variants/Kaufpaket01.txt` reassembles the nine public pages from `Kauf03.txt` through `Kauf11.txt` into one document. The original and Swift parsers return the same nine purchases. The native check requires a common portfolio and account number and ascending page numbers. An error on any page blocks the entire batch.
