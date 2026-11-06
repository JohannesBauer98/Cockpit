# akf bank

The 13 public text files were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/akfbank/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `AkfBankPDFExtractor`. It includes checksums for the inputs, JAR, and oracle. Run with the registered extractor:

```sh
python3 tools/oracle/run-pdf.py akfbank reference/akfbank/Kontoauszug*.txt
```

The comparison covers 27 transactions in original order, including six tax units. The fixtures exercise EUR credits, transfers, fees, fixed-term deposits, savings account closure, and interest settlements. The printed value date becomes the booking date. When several interest periods share a date, tax deductions immediately following the last interest block belong to that block, as in the original. Vermögen reconciles opening, transaction, and closing balances and requires unambiguous tax assignments. It rejects other account currencies, unknown transaction types, and composite statements. The references use extracted text.
