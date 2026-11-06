# UBS Switzerland AG

The 12 public statement texts are byte-for-byte copies from the Portfolio
Performance 0.90.0 snapshot under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/ubsag/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`UBSAGBankingAGPDFExtractor`. The comparison covers 12 transactions.

| Statement group | Texts | Transactions |
| --- | ---: | --- |
| UBS e-banking | 2 | 1 purchase and 1 sale |
| Exchange confirmations | 4 | 2 purchases and 2 sales |
| Corporate actions | 3 | 3 sales from a return of capital, a merger, or cash in lieu of fractional shares |
| Dividend payments | 2 | 2 credits |
| Securities custody | 1 | 1 fee transaction |

`existing-security.pp-0.90.0.json` contains seven original comparisons
for existing securities. The importer accounts for valuation currencies
when the statement gives an exchange rate. Valor and exchange symbols are
preserved in XML interchange.

For historical purchase confirmation `Kauf03.txt`, Vermögen checks the
conversion at the printed rate. It stores the inverse as the original does
and flags the difference in the preview. For the return of capital, the
preview reports an import as a sale with a share count. For cash in lieu of
fractional shares, it reports that the statement and value dates fall in
different years.

The checks use extracted text and cover the layouts described here.

```sh
python3 tools/oracle/run-pdf.py ubsag reference/ubsag/*.txt
PP_PDF_SECURITY_ISIN=LU0950674175 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py ubsag reference/ubsag/Kauf01.txt
```
