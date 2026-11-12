# Tiger Brokers (Singapore)

The eleven public text statements are byte-for-byte copies from Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/tigerbrokerspteltd/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`TigerBrokersPteLtdPDFExtractor` for all eleven statements. The results
contain checksums for the inputs, JAR, and oracle. `coverage.json` lists
each verified and blocked statement.

- Four public statements with eight transactions match the original. The
  comparison covers purchases with fees and paid dividends with withholding
  tax, including the wrapped tables introduced in late 2024. For those
  tables, the parser uses the stated phase to distinguish dividend accruals
  from payments.
- Six public statements remain fully blocked. In older formats 01, 04, 05,
  06, 07, and 08 the original calculates dividend share counts from a
  per-share amount already rounded to cents. The results differ from the
  quantities derived from the full printed per-share rate. These early tables
  do not directly establish the eligible share count. In 01 and 04 the original payable amount also omits
  the separately stated settlement fee. In 04 the original skips two
  deposits.
- Statement 11 has a [source-qualified correction](corrected.wrapped-purchase.json).
  The original omits the visible second purchase dated April 8, 2025. The
  native importer includes both purchases and eight paid dividends. It checks
  the full USD cash report, purchase quantity and principal totals, commission,
  platform and settlement fees, dividend gross and withholding, and opening
  and closing balances. A preview note discloses the additional purchase.
  The independent [driver](../../tools/oracle/run-tiger-wrapped-purchase.py)
  reruns the original JAR and derives the missing USD 108.42 purchase from
  one share at USD 106.43, USD 0.99 commission and USD 1.00 platform fee.
  It introduces no settlement fee where none is printed. The original first
  purchase and dividends are preserved. This yields ten financial transactions
  and twelve native ledger rows including the two purchase cash counterparts.
- Five derived probes with seven transactions verify additional variants.
  The probe from statement 01 imports the two deposits and the first
  purchase. It sets the settlement fee to zero for the positive comparison.
  The probes from 05, 07, and 08 isolate each trade table. The probe from 06
  imports the separately stated withholding tax refund. All five ran
  against the original JAR and are under `probes/`.

Automated checks use extracted text and cover paired transactions, XML
round trips, and rejection of contradictory information. Statements use
a USD account and a securities portfolio for purchases.

```sh
python3 tools/oracle/run-pdf.py tigerbrokerspteltd reference/tigerbrokerspteltd/*.txt
python3 tools/oracle/run-pdf.py tigerbrokerspteltd reference/tigerbrokerspteltd/probes/*.txt
python3 tools/oracle/run-tiger-wrapped-purchase.py > reference/tigerbrokerspteltd/corrected.wrapped-purchase.json
```
