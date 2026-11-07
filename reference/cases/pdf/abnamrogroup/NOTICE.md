# ABN AMRO Group

The three original texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/abnamrogroup/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`synthetic-before-tax-page.txt` keeps the first 20 complete pages of `Kontoauszug02.txt`, marks page 20 as the last page, and sets the summary closing balance to the amount printed on that page. This separate derived fixture tests the layouts before the contradictory tax page.
