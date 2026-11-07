# Aviva PLC

The four statement texts in `fixtures/` were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/avivaplc/`. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

The comparison uses the installed PP 0.90.0 JAR. It verifies six GBP purchases and sales, including multiple executions in one statement, a fund with no identifiers, and securities with ISIN, SEDOL, and Citicode. The WKN field stores the UK SEDOL, as in PP. The printed GBP equivalent determines the booking amount.
