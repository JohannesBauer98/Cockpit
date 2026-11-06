# Alpian

The nine public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/alpian/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `AlpianPDFExtractor`. It includes checksums for the inputs, JAR, and oracle. `coverage.json` lists the verified and blocked statements individually.

- Seven public statements with nine transactions match the original. They cover purchases, sales, a dividend with withholding tax and an ex-dividend date, fees, and cash inflows and outflows. For EUR trades settled in CHF, the exchange rate is derived from the two net amounts. Execution times, taxes, and gross amounts are compared.
- Both portfolio summaries contain 13 positions the original treats as unimportable and remain blocked in full. The original directs users to the individual statements for the listed transactions.
- Four additional oracle probes cover six transactions. The fee refund reverses the wording of the public fee statement and adds a minus sign. The year-crossing account statement keeps the public amounts and adjusts the statement period, booking dates, and value dates. Two original statements test reuse of a security already denominated in CHF.

The automated checks use extracted text and cover transactions, XML round trips, linked entries, and rejection of contradictory amounts, dates, or accounts. The verified documents use a CHF account and require a securities portfolio for trades.

```sh
python3 tools/oracle/run-pdf.py alpian reference/alpian/*.txt
python3 tools/oracle/run-pdf.py alpian reference/alpian/probes/*.txt
PP_PDF_SECURITY_ISIN=IE00B4K48X80 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py alpian reference/alpian/Kauf01.txt reference/alpian/Verkauf01.txt
```
