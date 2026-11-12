# Simpel S.A.

The four public text statements are byte-for-byte copies from Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/simpel/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

The original files ending in `.pp-0.90.0.json` come from runs with the installed
JAR and `SimpelPDFExtractor`. The synthetic statement under `probes/` adds a
case with Swiss thousands grouping.

The check covers two distributions, one purchase, and one sale in EUR. The
distributions give no share count. As in the original, the parser divides gross
by the amount per share and rounds to eight decimal places. A separate fund
statement documents any reinvestment. The check covers linked account and
portfolio bookings, notes, taxes, and XML round trips.

Register the adapter to reproduce the original output.

```sh
python3 tools/oracle/run-pdf.py simpel reference/simpel/*.txt
python3 tools/oracle/run-pdf.py simpel reference/simpel/probes/*.txt
```
