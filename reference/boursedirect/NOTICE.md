# Bourse Direct

The seven public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/boursedirect/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `BourseDirectPDFExtractor`. It includes checksums for the inputs, JAR, and oracle. Five public statements yield six transactions matched against the original, covering dividends with taxes, a deposit, two USD sales settled in EUR, and a custody fee. The FX statements identify the rate, foreign amount, fees, and tax separately. For a US coupon with no exchange rate, the original creates a EUR security when no security exists. An existing USD security with the same ISIN requires a documented rate.

`ReleveDeCompte01.txt` and `ReleveDeCompte02.txt` remain blocked. They include additional `INVESTISSEMENT ESPECES` cash movements that the original skips. In the second statement the original assigns the separate EUR 1.45 transaction tax to the purchase, although the printed net already equals gross plus brokerage. This conflict prevents import of the financial values under the original rule.

The derived texts under `derived/` verify three purchases without a separate cash movement and five purchases with unambiguous transaction tax arithmetic against the original JAR. Both remove the cash row. The second calculates the affected purchase net from gross, brokerage, and tax. The derived texts are separate probes.

```sh
python3 tools/oracle/run-pdf.py boursedirect reference/boursedirect/*.txt
python3 tools/oracle/run-pdf.py boursedirect reference/boursedirect/derived/*.txt
```
