# Austrian Anadi Bank

`Kontoauszug01.txt`, `Kontoauszug02.txt`, and `Kontoauszug03.txt` were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/austriananadibank/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the installed `AustrianAnadiBankPDFExtractor` output. Statements 02 and 03 account for eleven verified transactions. The visible rows in statement 01 add up to the table's closing balance of EUR 8,320.00, while the header shows EUR 24,348.95 and correspondingly higher credits. Vermögen rejects the conflicting balances. `synthetic-reconciled-fixed-term-opening.txt` aligns only the header credits and closing balance with the visible table. PP returns the same three transactions for this probe as for the unchanged statement. The derived comparison in `synthetic.pp-0.90.0.json` includes the fixed-term deposit.

Run with the registered extractor:

```sh
python3 tools/oracle/run-pdf.py austriananadibank reference/austriananadibank/Kontoauszug*.txt
python3 tools/oracle/run-pdf.py austriananadibank reference/austriananadibank/synthetic-reconciled-fixed-term-opening.txt
```

The verified scope covers transfers, fixed-term deposits, separate repayments and net interest on those deposits, and interest settlements with capital gains withholding tax. Vermögen reconciles header, table, and transaction totals. It rejects other account currencies, unknown transaction types, and composite statements. The references use extracted text.
