# Volkswagen Bank

`Kontoauszug01.txt` is a byte-for-byte copy from the PP 0.90.0 tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/volkswagenbank/`.
It was authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`VolkswagenBankPDFExtractor`. `synthetic.pp-0.90.0.json` uses a derived
test statement with a regular credit, a regular debit, and church tax.
Both files contain checksums for the inputs, JAR, and oracle.
Register the extractor to reproduce the output.

```sh
python3 tools/oracle/run-pdf.py volkswagenbank reference/volkswagenbank/Kontoauszug01.txt
python3 tools/oracle/run-pdf.py volkswagenbank reference/volkswagenbank/synthetic-regular-transfers-and-church-tax.txt
```

The documented scope covers EUR account statements, credits, debits,
and interest credits with unambiguously assigned taxes. The booking uses
the printed value date. The importer deducts taxes from interest and keeps
units in original order. The native check reconciles booked amounts with the
opening and closing balances. The importer rejects unknown transaction rows
and ambiguous tax assignments. The references contain extracted text.
