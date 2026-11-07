# UmweltBank AG

The three text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/umweltbankag/` and are covered by the accompanying EPL-1.0. The expected values come from the installed original JAR.

The comparison covers a purchase confirmation with commission and a single-page account statement with a standing order credit and a securities purchase. The variant `Kauf100ProzentOhneEntgelt.txt` removes the fee and adjusts the payment amount to the stated market value minus the rebate. `KontoauszugDauerauftragSoll.txt` changes the standing order to a debit, sets a different value date, and corrects the closing balance. Both variants match the original JAR.

The fixed-price purchase `Kauf02.txt` contains a fully reconciled debit of EUR 12,907.21. The original JAR returns EUR 12,659.45 and records an additional EUR 247.76 fee unit. The Swift adapter rejects the entire statement. It also rejects incomplete or multipage account statements, unknown transaction types, and inconsistent balances.
