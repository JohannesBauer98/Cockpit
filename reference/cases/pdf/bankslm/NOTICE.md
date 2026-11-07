# Bank SLM AG

The seven public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bankslm/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the installed `BankSLMPDFExtractor` output. The seven transactions comprise three purchases, two sales, and two dividends. The comparison covers older Spar + Leihkasse Münsingen statements, Swiss numeric formats, partial fills, EUR-to-CHF trade conversion, and Swiss and foreign taxes.

`variants.pp-0.90.0.json` contains two original comparisons for reusing the Valor number from the dividend statement in a subsequent purchase or sale. A third comparison checks a EUR dividend for an existing CHF security. The printed CHF equivalent leaves the EUR booking currency unchanged.

The references use extracted text and cover the compared layouts.

```sh
python3 tools/oracle/run-pdf.py bankslm reference/bankslm/*.txt
python3 tools/oracle/run-pdf.py bankslm --combine reference/bankslm/Dividende02.txt reference/bankslm/Kauf01.txt
PP_PDF_SECURITY_ISIN=FI0009000681 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py bankslm reference/bankslm/Dividende02.txt
```
