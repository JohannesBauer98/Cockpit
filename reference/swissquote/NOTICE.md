# Swissquote and Yuh

The 44 public text statements are byte-for-byte copies from Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/swissquote/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`original.pp-0.90.0.json` contains output from the installed
`SwissquotePDFExtractor` for the complete public corpus. The results contain
checksums for the inputs, JAR, and oracle. The original extractor receives
local CoinGecko metadata for Bitcoin.

- The full comparison covers 38 statements with 44 transactions. It checks Swiss
  and English securities confirmations, fractional shares, options with a
  contract multiplier, a Bitcoin purchase, dividends, capital gains, option
  premiums, payments, and account statements. NKNs remain in the WKN field.
  Exchange rates from the two DKK confirmations are rounded to the native
  model's twelve decimal places for comparison.
- The two account statements import the fees, debit interest, and incoming
  funds the original supports. A warning identifies additional summaries of
  trades, income, and transfers. Those transactions require individual
  confirmations. Every imported currency needs an unambiguous account mapping.
- Six statements remain fully blocked. The original marks a security transfer
  and an option expiry as unimportable. `Kauf05.txt` contains a Trading Credit
  the original omits when calculating commission. `Sell01.txt` shows a CHF 2.75
  commission missing from the original output. `Dividende14.txt` shows USD 23.29
  in withholding tax. The original calculates USD 23.30 from the rounded CHF
  amount. `Zinsabrechnung01.txt` contains multiple currency columns. The
  original assigns the stated CHF equivalents to the USD and EUR transactions.

`coverage.json` lists each verified and blocked statement.
`probes/ZinsabrechnungCHF.txt` is the unchanged first section of
`Zinsabrechnung01.txt` through the sender line. It verifies the
single-currency interest rule. The other original probes check existing CHF
securities in trade and income documents. Automated checks use extracted text
and also cover XML round trips, paired transactions, and rejection of
contradictory amounts or accounts.

```sh
python3 tools/oracle/run-pdf.py swissquote reference/swissquote/*.txt
python3 tools/oracle/run-pdf.py swissquote reference/swissquote/probes/ZinsabrechnungCHF.txt
PP_PDF_SECURITY_ISIN=DK0010268606 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py swissquote reference/swissquote/Kauf03.txt reference/swissquote/Verkauf02.txt
PP_PDF_SECURITY_ISIN=SE0015811955 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py swissquote reference/swissquote/Dividende12.txt
PP_PDF_SECURITY_ISIN=US82889N6739 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py swissquote reference/swissquote/Dividende08.txt
```
