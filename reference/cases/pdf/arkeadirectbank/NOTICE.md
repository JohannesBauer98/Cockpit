# Arkéa Direct Bank

The 17 public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/arkeadirectbank/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the installed `ArkeaDirectBankPDFExtractor` output for 32 compared transactions.

| Statement group | Texts | Transactions |
| --- | ---: | --- |
| Avis d’opérations and subscription results | 10 | 16 purchases and sales, including partial executions, subscription rights, and fund subscriptions |
| Income statements | 3 | 3 distributions |
| PEA cash statement | 1 | 9 deposits and adjustments |
| Financial transaction tax (TTF) | 3 | 4 tax debits |

`batch.pp-0.90.0.json` records four original comparisons for selected trades and TTF documents. Vermögen applies the tax when the security, trading day, quantity, account currency, and taxable gross value match uniquely. It retains both source files. Unmatched taxes remain cash transactions. Ambiguous matches stay separate and are reported in the preview.

The PEA statement directs users to individual documents for securities activity and tax entries. The import verifies both transaction totals and reports a differing closing balance. The references use extracted EUR statement text. Other PDF layouts and currencies remain outside the comparison.

```sh
python3 tools/oracle/run-pdf.py arkeadirectbank reference/arkeadirectbank/*.txt
python3 tools/oracle/run-pdf.py arkeadirectbank --combine reference/arkeadirectbank/Achat07.txt reference/arkeadirectbank/AchatTaxesTreatment07.txt
```
