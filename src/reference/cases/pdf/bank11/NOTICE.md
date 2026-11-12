# Bank11 account statements

The two text files were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bank11/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `Bank11PDFExtractor` for both public test files. It includes checksums for the inputs, JAR, and oracle. Run with the registered extractor:

```sh
python3 tools/oracle/run-pdf.py bank11 reference/bank11/Kontoauszug*.txt
```

The comparison covers 34 EUR transactions in original order, including incoming and outgoing payments, an account transfer, and credit interest. Vermögen reconciles amounts with the printed opening and closing balances. It rejects unknown transaction rows, foreign currencies, and documents with an ambiguous account or statement number. The references use extracted text.
