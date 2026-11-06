# DADAT

The 37 public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/dadatbankenhaus/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `DADATBankenhausPDFExtractor`. It includes checksums for the inputs, JAR, and oracle. `coverage.json` lists the verified and blocked statements individually.

- Twenty-nine public statements with 46 transaction rows match the original. They cover individual trade confirmations, investment plan purchases, sales, dividends, foreign currencies, fees, tax on deemed distributions, KESt loss offsets, deposits, withdrawals, account transfers, and percentage-quoted bonds with accrued interest. Account statements are parsed from transaction rows.
- Eight documents remain blocked in full. The reversal contains seven positions rejected by the original. Account statements 09 and 20 show debit interest charges that the original treats as credits. Account statements 18 and 19 place an incoming payment outside the booking period. Statement 28 shows a transfer in January 2025, while the original uses 2024. For dividends 02 and 04, the original's foreign gross reconstructed from rounded EUR amounts differs from the statement.
- Three additional oracle probes verify five transaction rows. The derived `probes/UmbuchungEingang.txt` puts the opening balance from statement 28 in the same year as the printed transfer. Two original statements test an existing EUR security traded in foreign currency.

The tests use extracted text and include XML round trips and linked entries. The verified statements use a EUR account, and trades also require a securities portfolio. Account transfers require an explicitly selected second EUR account.

```sh
python3 tools/oracle/run-pdf.py dadatbankenhaus reference/dadatbankenhaus/*.txt
python3 tools/oracle/run-pdf.py dadatbankenhaus reference/dadatbankenhaus/probes/UmbuchungEingang.txt
PP_PDF_SECURITY_ISIN=US2561631068 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py dadatbankenhaus reference/dadatbankenhaus/Kontoauszug03.txt reference/dadatbankenhaus/Kontoauszug04.txt
```
