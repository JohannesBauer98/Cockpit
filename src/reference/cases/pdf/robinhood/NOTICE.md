# Robinhood Financial LLC

The public text statement is a byte-for-byte copy from Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/robinhood/`.
It was authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`RobinhoodPDFExtractor`. The additional synthetic text under `probes/`
compares ambiguous and unmatched withholding taxes and an incoming IRA
transfer. The results contain checksums for the oracle and its inputs.

The check covers the documented statement layout for a personal US brokerage
account in USD. Before merging unambiguous withholding tax entries, the
transactions reconcile with the debit and credit totals in the activity table.
As in the original, unsettled trades and internal sweep transactions stay
outside the import. The statement gives no ex-date. The nine-character CUSIP
stays in the WKN field as in the original. The evidence uses extracted text and
synthetic destinations.

Register the adapter to reproduce the original output.

```sh
python3 tools/oracle/run-pdf.py robinhood reference/robinhood/*.txt
python3 tools/oracle/run-pdf.py robinhood reference/robinhood/probes/*.txt
```
