# Tradegate AG

The 19 text files are byte-for-byte copies from the PP 0.90.0 tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/tradegateag/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`TradegateAGPDFExtractor`. The JSON includes checksums for the inputs,
JAR, and oracle. Register the extractor to reproduce the output.

```sh
python3 tools/oracle/run-pdf.py tradegateag reference/tradegateag/*.txt
```

The corpus covers six EUR trade confirmations, including a partial execution
at a blended price and an investment plan, five dividend statements with
EUR and USD distributions, three tax adjustments, two account movements,
and two charged advance lump-sum tax statements. The tax-free advance
lump-sum case produces a notice. The native checks compare share quantities,
timestamps, security identifiers, notes, and ordered tax and FX units.
As in the original, the printed dividend ex-date is excluded from the
transaction metadata in this layout.

The importer rejects unverified FX trade confirmations, nonzero trading fees,
unknown account statement rows, and nonzero closing settlements.
The references contain extracted text.
