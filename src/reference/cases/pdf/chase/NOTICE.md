# Chase instant-access savings

`Kontoauszug01.txt` and `Kontoauszug02.txt` were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/chase/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `ChasePDFExtractor` for both public test files. It includes checksums for the inputs, JAR, and oracle. Run with the registered extractor:

```sh
python3 tools/oracle/run-pdf.py chase reference/chase/Kontoauszug*.txt
```

The comparison covers four transactions from German EUR savings statements, including transfer notes and three ordered tax amounts, one of which is explicitly zero church tax. The printed interest is the net credit and is used as in the original. Vermögen checks running balances and statement totals. It rejects other account currencies, unknown transaction rows, and ambiguous tax deductions. The references use extracted text.
