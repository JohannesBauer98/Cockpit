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
- Seven public statements remain fully blocked. In older formats 01, 04, 05,
  06, 07, and 08 the original calculates dividend share counts from a
  per-share amount already rounded to cents. The results differ from the
  stated quantities. In 01 and 04 the original payable amount also omits
  the separately stated settlement fee. In 04 the original skips two
  deposits. In 11 the original omits the visible second purchase dated
  April 8, 2025.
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
```
