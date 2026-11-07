# Suresse Direkt Bank

`Kontoauszug01.txt` and `Kontoauszug02.txt` are byte-for-byte copies from the
PP 0.90.0 tag (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/suressedirektbank/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`SuresseDirektBankPDFExtractor` for both public test files.
`synthetic-tax-conflict.txt` is a derived rejection probe. It shows EUR 8.25
gross interest, EUR 1.25 tax, and EUR 7.00 net interest. The account credit
and new balance confirm EUR 7.00. PP 0.90.0 deducts the tax again and produces
a EUR 5.75 interest transaction. Vermögen rejects this layout until the net
amount can be assigned reliably. `synthetic-tax-conflict.pp-0.90.0.json`
records the differing original output.

Register the extractor to reproduce the output.

```sh
python3 tools/oracle/run-pdf.py suressedirektbank reference/suressedirektbank/Kontoauszug*.txt
python3 tools/oracle/run-pdf.py suressedirektbank reference/suressedirektbank/synthetic-tax-conflict.txt
```

The comparison checks transfer references, tax-free EUR interest settlements,
booking dates, and interest period end dates in original order. One file can
contain successive statement sections for the same account and year.
Native checks reconcile balances and match the interest attachment to the
corresponding booking row. The references contain extracted text.
