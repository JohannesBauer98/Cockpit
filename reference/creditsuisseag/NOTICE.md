# Credit Suisse AG

The six public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/creditsuisseag/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the installed `CreditSuisseAGPDFExtractor` output. Seven transactions across five statements match, including stock and bond purchases, a stock sale, a dividend, semiannual interest, and two separate fee refunds for online discounts.

The native import blocks `Verkauf02.txt`. The printed USD 111,673.83 credit already includes the online discount. The original produces a USD 111,718.52 sale and a separate USD 44.69 fee refund, totaling USD 111,763.21. The preview reports the conflict and requires manual entry.

In `Kauf01.txt`, the account amount includes USD 2.00 of foreign charges. The original output includes them in gross trade value. The native preview reports this and retains the same amounts and cost units. A derived variant labeled `Kosten und Abgaben` verifies a separate fee unit in the original JAR and the Swift check.

The checks use extracted USD and EUR statement text. Other layouts and foreign-currency conversions remain outside the comparison.

```sh
python3 tools/oracle/run-pdf.py creditsuisseag reference/creditsuisseag/*.txt
```
