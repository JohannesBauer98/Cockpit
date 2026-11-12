# C24 account statements

The eight text files were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/c24bankgmbh/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `C24BankGmbHPDFExtractor` for all eight test files. It includes checksums for the inputs, JAR, and oracle. The run used a copy of the repository oracle with the C24 extractor registered. The registration is now integrated, so the same cases can be rerun:

```sh
python3 tools/oracle/run-pdf.py c24 reference/c24/Kontoauszug*.txt
```

The verified scope includes regular and provisional EUR statements, 67 cash transactions with three tax amounts assigned by date, multiline transaction notes, and page-break detection. Interest amounts match the original and carry taxes as separate units. Printed balances in the anonymized samples are outside the comparison. The import rejects foreign-currency rows and ambiguous tax assignments. The references use extracted text.
