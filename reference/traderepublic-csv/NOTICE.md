# Trade Republic, CSV-Transaktionsexporte

`TransactionExport01.csv` bis `TransactionExport06.csv` stammen bytegetreu aus dem öffentlichen Testkorpus von Portfolio Performance 0.90.0. Die Quellen liegen unter `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/traderepublic/` im Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Andreas Buchen und Mitwirkende, Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

Der Originalvergleich führt den `TradeRepublicCSVExtractor` mit Wertpapiercache und Nachbearbeitung aus dem installierten PP-JAR aus.

```sh
python3 tools/oracle/run-pdf.py traderepublic-csv reference/traderepublic-csv/TransactionExport*.csv
```
