# KFintech

The three public statement texts are byte-for-byte copies from Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/kfintech/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The Eclipse Public License 1.0 applies.
The license is at [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` contains the output of the installed
`KFintechPDFExtractor` for all three statements. The result file includes
checksums for the inputs, JAR, and oracle.

The comparison covers purchases and investment plans, redemptions,
fund switches, distributions, tax and fee assignments, ISINs split
across lines, and original booking notes. The preview flags omitted SIP
purchase reversals, folio rows without an ISIN, failed purchases, holdings
consolidations, and STT rows without a matching fund switch. Two opening
positions receive a nominal value of INR 1, as in the original.
An INR account is required, and trade bookings also require a securities
portfolio. The importer rejects unrecognized financial rows.

The references use extracted text. You can reproduce the original
output with the registered adapter.

```sh
python3 tools/oracle/run-pdf.py kfintech reference/kfintech/*.txt
```
