# Gladbacher Bank AG

The four public statement texts are byte-for-byte copies from the Portfolio
Performance 0.90.0 snapshot at
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/gladbacherbankag/`.
The authors are Andreas Buchen and the Portfolio Performance contributors.
The Eclipse Public License 1.0 applies. [License](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` contains the output of the installed
`GladbacherBankAGPDFExtractor` for one purchase, two sales, and a cash
dividend. The purchase, first sale, and dividend match the reference in
the native comparison. `existing-security.pp-0.90.0.json` documents the
additional dividend comparison with an existing EUR security.

`Verkauf02.txt` remains blocked in the native preview. The statement lists
a gross amount of EUR 2,184.60. The original JAR treats the EUR 35.23 in
creditable withholding tax as an additional deduction and calculates
EUR 2,219.83 gross for the same credit. In a derived check without this
withholding tax line, both the JAR and the native import match the printed
gross amount. A second derived case verifies withholding tax handling for
a dividend with only creditable withholding tax.

The references cover extracted text. Other layouts, transaction types,
and currency combinations remain outside this comparison.

```sh
python3 tools/oracle/run-pdf.py gladbacherbankag reference/gladbacherbankag/*.txt
PP_PDF_SECURITY_ISIN=US0311001004 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py gladbacherbankag reference/gladbacherbankag/Dividende01.txt
```
