# Import fixture provenance and scope

The public IB Flex and statement parsing cases were compared with Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Andreas Buchen and the respective Portfolio Performance contributors retain copyright in the upstream references. Copied fixtures and derived parser files that cite the original source are under the [Eclipse Public License 1.0](../../../LICENSE). CSV parsing is a separate Swift implementation of the quoted table format.

The upstream extractors are under `name.abuchen.portfolio/src/name/abuchen/portfolio/datatransfer/`. The original Flex class is `ibflex/IBFlexStatementExtractor.java`. The matching PDF classes under `pdf/` are `TradeRepublicPDFExtractor`, `ScalableCapitalPDFExtractor`, `BaaderBankPDFExtractor`, `INGDiBaPDFExtractor`, `DkbPDFExtractor`, `ComdirectPDFExtractor`, `ConsorsbankPDFExtractor`, `SBrokerPDFExtractor`, `CommerzbankPDFExtractor`, `PostbankPDFExtractor`, and `FinTechGroupBankPDFExtractor`.

The 293 `{traderepublic,scalablecapital,baaderbank,ingdiba,dkb,comdirect,consorsbank,sbroker,commerzbank,postbank,fintechgroupbank}-*.txt` documents come unchanged from the corresponding upstream folders under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/`. The 22 documents under [import-rejections](../cases/imports/import-rejections/) come from the same public tests and exercise intentional refusals. Files starting with `synthetic-` were created for this project or are marked as derived probes.

The parser compares the recorded purchase, sale, investment plan, and dividend layouts. Dividends with supported FX preserve the original security currency and a gross-value unit with the foreign amount and rate. Unresolved net totals, unsupported document types, and other unverified cases remain protected. The `Postbank-Vorabpauschale02` case is a tax-free skip and creates neither a booking nor a security.

The 39 included public FinTechGroupBank/Flatex documents are byte-identical to PP 0.90.0 and valid UTF-8. The oracle and native test decoder apply the original reader's replacement policy for future invalid UTF-8 and hash the original source bytes. The four `synthetic-fintech-fx-*` documents are derived probes for three rounding cases and one rejected nonzero fee omission. They are outside the original corpus count.

`synthetic-csv-fx-scenarios.json` and `synthetic-csv-fx-buy.csv` are synthetic. The oracle runs the cases through the original CSV extractor with explicit column formats. They are outside the PDF corpus count.

See [Import coverage and boundaries](../../../docs/guides/import-formats.md) for current format support and [the project notice](../../../NOTICE) for repository attribution.

`synthetic-csv-additional-fx.json` contains standalone rates on buys, sells and deliveries, and exact rates implied by gross and booking amounts. The [recorded original](../cases/csv/csv-additional-fx/csv-additional-fx.pp-0.90.0.json) uses the installed PP 0.90.0 CSV extractors.

`synthetic-csv-holdings-fx.json` compares explicit FX, standalone rates and exactly implied rates for purchase pairs. Vermögen accepts these transaction CSV fields on holdings rows. The [original transaction extractor results](../cases/csv/csv-holdings-fx/csv-holdings-fx.pp-0.90.0.json) verify the financial pairs. The original holdings extractor has no FX columns.
