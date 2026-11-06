# Bondora Capital

The 18 public text files were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bondoracapital/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` records the output of the installed `BondoraCapitalPDFExtractor`. It includes checksums for the inputs, JAR, and oracle. Run with the registered extractor:

```sh
python3 tools/oracle/run-pdf.py bondoracapital reference/bondoracapital/Kontoauszug*.txt
```

The comparison covers 307 transactions with German and English payment types, several date formats, and EUR amounts using periods, commas, apostrophes, or spaces. Slash-delimited dates follow month, day, year order, as in the original. Return subrows and known internal movements produce no separate transactions.

Partial statements remain importable despite conflicting balances when every visible transaction row and the table total can be read. Vermögen reports balance differences and omitted internal movements in the preview. Unknown or truncated rows, a missing closing total, and foreign currencies block the document. The references use extracted text.
