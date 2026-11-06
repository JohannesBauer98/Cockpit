# XTB-Originalreferenz

`EUR_account_sample.csv` stammt unverändert aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/xtb/` im Portfolio-Performance-Tag 0.90.0 (Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`). Lizenz und Urheberrecht siehe `LICENSE` und `NOTICE` im Repository-Stamm. `EUR_ten_column_sample.csv` verwendet dieselben Buchungswerte mit der zweiten Spaltenreihenfolge aus dem Originalparser.

`python3 tools/oracle/run-pdf.py xtb-csv reference/xtb-csv/EUR_account_sample.csv` ruft den originalen CSV-Extractor im installierten 0.90.0-JAR auf. Der native Vergleich prüft Datum, Typ, Beträge, Stücke, Notiz, Kennung, Währung und Units. Die zwei intern ausgeglichenen Transferpaare erscheinen als Hinweis in der Vorschau.
