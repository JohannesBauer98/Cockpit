# apoBank

The three public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/apobank/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the installed `ApoBankPDFExtractor` output for a purchase, a foreign-currency sale, and a cash dividend. The comparison includes fractional shares, trade value, currency conversion, withholding tax including explicit zero units, the ex-dividend date, and the first-page reference on multi-page statements.

`existing-security.pp-0.90.0.json` covers a foreign-currency sale for an existing EUR security. A derived probe confirms original currency conversion when it differs by one cent from the printed foreign amount. The purchase quote check accounts for the precision shown on the statement.

The references use extracted text. Other layouts, foreign-currency purchases, and income conversions remain outside this comparison.

```sh
python3 tools/oracle/run-pdf.py apobank reference/apobank/*.txt
PP_PDF_SECURITY_ISIN=IE000CFH1JX2 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py apobank reference/apobank/Verkauf01.txt
```
