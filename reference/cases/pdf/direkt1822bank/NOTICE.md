# 1822direkt

The 17 original texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/direkt1822bank/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`synthetic-kontoauszug-abgestimmt.txt` derives a single-account statement from `Kontoauszug02.txt` with a fictional IBAN and a reconcilable closing balance. `synthetic-verkauf-abgestimmt.txt` reconciles execution price, fees, and net proceeds from `Verkauf01.txt` and aligns value dates and order numbers. Both variants are counted separately.
