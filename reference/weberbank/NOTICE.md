# Weberbank Actiengesellschaft

The eight public statement texts are byte-for-byte copies from the Portfolio
Performance 0.90.0 snapshot under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/weberbank/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`WeberbankPDFExtractor`. The comparison covers ten transactions from two
purchases, two sales, four income statements, and two tax refunds included
in trade confirmations. It verifies accrued interest, bond coupons,
conversion to EUR, withholding tax, ex-dates, and statement references.

`existing-security.pp-0.90.0.json` contains four original comparisons for
existing EUR securities. The two additional derived tests verify the fallback
to creditable withholding tax and the handling of a debit from a tax adjustment.
The original produces no refund transaction for the debit. Vermögen shows a
notice to record it manually.

The references use extracted text and cover the layouts described here.

```sh
python3 tools/oracle/run-pdf.py weberbank reference/weberbank/*.txt
PP_PDF_SECURITY_ISIN=NO0010875230 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py weberbank reference/weberbank/Kauf02.txt
```
