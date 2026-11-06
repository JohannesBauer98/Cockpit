# Trade Republic CSV transaction exports

`TransactionExport01.csv` through `TransactionExport06.csv` are byte-for-byte copies from the public Portfolio Performance 0.90.0 test corpus. The sources are under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/traderepublic/` at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. The authors are Andreas Buchen and contributors. [Eclipse Public License 1.0](../importers/LICENSE-PP.txt)

The original comparison runs `TradeRepublicCSVExtractor` with the security cache and post-processing from the installed PP JAR.

```sh
python3 tools/oracle/run-pdf.py traderepublic-csv reference/traderepublic-csv/TransactionExport*.csv
```
