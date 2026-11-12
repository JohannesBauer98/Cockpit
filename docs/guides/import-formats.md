# Import formats and limits

Cockpit imports unencrypted Portfolio Performance XML (format 70), mapped CSV
files, selected Interactive Brokers Flex records, and supported text-based PDF
statements. Use PP XML when you need to retain linked transactions and their
fee, tax, or exchange-rate details.

Check the preview for destination accounts, duplicate rows, skips and errors.
Resolve errors or deselect the failed file before applying a batch. The
[recorded comparisons](../../src/reference/README.md) identify the layouts and
fields checked against Portfolio Performance.

## XML, CSV, and IB Flex

| Format | Supported scope | Boundaries |
| --- | --- | --- |
| PP XML | Format 70 with relative and ID-based references, modeled portfolio data, and preserved unknown metadata | Other format versions, lossy transformations, and unrepresentable references are rejected. Refer to [Architecture](../contributing/architecture.md) for preservation rules. |
| Transaction CSV | Quoted multiline fields, configurable column mappings and numeric formats, trades, cash bookings, deliveries, and explicit transfers | Select fixed targets or opt in to resolving the cash and securities account names on each row. Missing, ambiguous, inactive, or incompatible targets and unsupported FX or capital actions block the preview. |
| Holdings CSV | Creates a purchase and matching cash debit per selected row, with optional historical quotes | One account and one portfolio per file. The booking currency must match the cash account. A different security currency needs explicit FX fields or a supported standalone rate for an existing security. Possible duplicate pairs are initially deselected. |
| Security CSV | New securities and selected note, quote, date, and price limit updates | Identity and unrelated metadata are preserved. Empty cells leave fields unchanged. Unknown mappings and conflicting prices are rejected. |
| Quote CSV | Date and quote mappings, up to eight decimal places, and historical quote export | Each file belongs to a selected security. Conflicting duplicate dates are rejected. |
| XTB and Trade Republic CSV | Selected broker-native transaction exports | XTB cash operations require one account with the currency from the filename. Unbalanced internal XTB transfers and unresolved Trade Republic corrections are rejected. |
| Transaction CSV export | Readable journal rows with dates, amounts, currencies, shares, and notes | The export omits detail needed for a lossless round trip, including units and pair IDs. Use PP XML for interchange. |
| IB Flex trades | STK, ETF, BOND, OPT, FUND, WAR, IOPT, and FOP executions with supported fees, taxes, multipliers, and reversals | Unverified asset classes and foreign commission assignments are rejected. |
| IB Flex cash and actions | Selected cash bookings, SalesTax, equity corporate actions, and CASH trades with explicit currency-to-account mappings | For multiple source accounts, assign each statement its own destination accounts by currency and a securities account if needed. Conflicting IDs, missing destinations, repeated statements for the same source, negative dividend corrections, and Transfer, FxTransaction, OptionEAE, and SLBActivity sections are protected. |

### Explicit CSV FX and transfers

When all three FX fields are supplied, multiply `gross` in `currencyGross` by `exchangeRate` to obtain gross in the booking currency. Buy and inbound delivery add costs to gross. Sell, outbound delivery, and dividends subtract costs. Same-currency inputs require a rate of 1 and consistent amounts.

The importer also accepts a standalone rate for selected cash bookings and for buys, sells, and deliveries with a known foreign security currency. This rate converts from the booking currency to the security currency. If the row provides both amounts but leaves the rate blank, the importer can derive it when there are no applied fees or taxes and the two amounts imply an exact decimal rate within the stored precision. Contradictory amounts, invalid currencies and unsafe rounding block the preview. See the [baseline matrix](../../src/reference/cases/csv/csv-explicit/native-csv-explicit.comparison.json), [standalone account rate cases](../../src/reference/cases/csv/csv-rate-only/csv-rate-only.pp-0.90.0.json), and [additional rate cases](../../src/reference/cases/csv/csv-additional-fx/csv-additional-fx.pp-0.90.0.json).

For cash transfers, OUT moves from the main account to the counterpart and IN moves in the opposite direction. Securities transfers follow the original mapping in the compared cases, with the main portfolio as source for both directions. The UI explains this behavior for IN. Use two distinct current targets. For cash transfers between currencies, provide explicit amounts, currencies, and a rate that reconcile. See the [transfer comparison](../../src/reference/cases/csv/csv-transfers/native-csv-transfers.comparison.json).

To route each row individually, select **Use account and portfolio names from each CSV row**. Supply the exact names in `Konto` and `Depot` (or `Cash Account` and `Securities Account`). A buy or sell needs both. A cash booking only needs the account; a delivery only needs the securities account. Transfers need both sides of one type, using `Gegenkonto` or `Gegendepot` for the counterpart. The journal's generic `Konto/Depot` column does not select a destination. Check the actual destinations in the preview before confirming.

For holdings, keep `Wert` and `Währung` in the selected cash account's currency. Map `Bruttobetrag`, `Währung Bruttobetrag` and `Wechselkurs` to preserve a different security currency. The same exact implied-rate and standalone-rate rules apply. Historical quotes use the security currency. The [holdings FX comparison](../../src/reference/cases/csv/csv-holdings-fx/csv-holdings-fx.pp-0.90.0.json) compares the resulting purchase pairs with the original transaction CSV extractor. The original holdings layout has no FX fields.

For IB Flex, the [original multi-account fixture](../../src/reference/cases/flex/ibflex-multiple-accounts/ibflex-multiple-accounts.pp-0.90.0.json) has source IDs in its statement headers and no IDs on the booking rows. Cockpit routes the two deposits to separate selected EUR accounts. Reversal and withholding tax matching stays inside each source statement.

## PDF statement families

Use a text-based PDF and check the booking against the statement before
applying it. The [public PDF corpus](../../src/reference/cases/evidence/pdf-corpus/native-pdf-corpus.comparison.json)
lists each compared statement and its outcome. The text fixtures test the
parser; they do not establish extraction coverage for every PDF layout.

- Comdirect and Commerzbank reconcile eligible tax documents after batch selection. Matching is scoped to the bank, security, and day. Ambiguous pairs block the selected batch. [Targobank](../../src/reference/cases/pdf/targobank/native.comparison.json) and [Arkéa Direct Bank](../../src/reference/cases/pdf/arkeadirectbank/native.comparison.json) also reconcile eligible separate tax documents under their own rules.
- S Broker and Sparkasse support the [additional capital repayment, accumulation tax and sale adjustment cases](../../src/reference/cases/pdf/sbroker-additional/NOTICE.md). Accumulation tax cash is reconciled against the printed tax liquidity. If a sale and refund name different cash accounts, open **Additional accounts from PDFs** and select the refund's counterpart in the same currency. The preview shows the source-account mapping and both destinations.
- Deutsche Bank compares all 50 original text fixtures, including 36 financial matches and five pure skips. Nine protected variants remain. The anonymized sample balances do not establish full statement reconciliation. See the [Deutsche Bank comparison](../../src/reference/cases/pdf/deutschebank/native-deutschebank.comparison.json).
- Trade Republic compares 188 financial statements and five pure skips across 248 original fixtures. The [inventory](../../src/reference/cases/pdf/traderepublic-complete/inventory.json) separates original failures, unresolved original assignments, and document conflicts. Selected dividend corrections have a separate workflow requiring a unique existing booking and confirmation.
- Deka supports the [qualified pension-contract reports](../../src/reference/cases/pdf/dekabank/NOTICE.md), including switches, reinvestment, fees funded by share sales, valued outgoing repayments and purchases from tax refunds. Full contract and fund holdings, page sequences, dates, printed precision and switch amounts must reconcile. The preview discloses corrected dividend quantities and preserved full fund names. Nonzero movements printed with zero shares require exact broker quantities.
- PostFinance supports the [complete mixed CHF account statement](../../src/reference/cases/pdf/postfinance/NOTICE.md) with 27 original cash bookings. Three securities cash movements reconcile with every printed balance and total but require separate securities statements, as in PP. The preview discloses their net CHF -100.37; the cash-only import does not claim the bank closing balance.
- Tiger Brokers supports the [source-qualified wrapped purchase](../../src/reference/cases/pdf/tigerbrokerspteltd/NOTICE.md) that PP 0.90.0 omits. Both purchases and all eight paid dividends must reconcile with the complete USD cash report, fee components and trade totals. The preview discloses the additional purchase.
- Saxo Bank supports the [separate commission credit](../../src/reference/cases/pdf/saxobank/NOTICE.md) on its matched CHF sale. The sale and refund are selected together and reconcile with the printed cash settlement. The source-derived correction preserves both the original commission debit and its separately dated credit.
### Flatex / FinTechGroupBank

Support is limited to the reconciled variants in these cases. Contradictory
totals and missing currency evidence remain protected. Incoming-lot
valuations use the full printed price and one final cent rounding; the
preview identifies the difference from PP 0.90.0.

| Coverage | Reference cases |
| --- | --- |
| Exchange rates and cash statements | [FX rounding](../../src/reference/cases/pdf/fintechgroupbank/native-fintechgroupbank-fx.comparison.json), [Cash statements](../../src/reference/cases/pdf/fintechgroupbank-cash/NOTICE.md) |
| Trades, fees and refunds | [Purchase refunds](../../src/reference/cases/pdf/fintechgroupbank-refund/NOTICE.md), [Sale refunds](../../src/reference/cases/pdf/fintechgroupbank-sale-refund/NOTICE.md), [Trade summaries](../../src/reference/cases/pdf/fintechgroupbank-summary/NOTICE.md), [Nominal bond trades](../../src/reference/cases/pdf/fintechgroupbank-nominal-purchase/NOTICE.md), [Crypto trades](../../src/reference/cases/pdf/fintechgroupbank-crypto/NOTICE.md) |
| Redemptions and fractional disposals | [Redemptions and incoming lots](../../src/reference/cases/pdf/fintechgroupbank-redemptions/NOTICE.md), [Fractional disposals](../../src/reference/cases/pdf/fintechgroupbank-fractional-sale/NOTICE.md) |
| Taxes and distributions | [Fund tax](../../src/reference/cases/pdf/fintechgroupbank-fund-tax/NOTICE.md), [Foreign income](../../src/reference/cases/pdf/fintechgroupbank-foreign-income/NOTICE.md), [Corporate income and closing](../../src/reference/cases/pdf/fintechgroupbank-corporate-income/NOTICE.md), [Negative distributions](../../src/reference/cases/pdf/fintechgroupbank-negative-distribution/NOTICE.md) |

## Known limits

- **PDF:** Some statement variants remain protected when amounts, document
  identity or reconciliation are uncertain. A correction that changes an
  existing booking requires a unique match.
- **CSV:** Implicit foreign exchange and capital actions that cannot be
  expressed as supported transactions may require PP XML. Contradictory
  figures block the preview.
- **IB Flex:** Foreign commissions, negative dividend corrections and sections
  listed as protected above require further evidence. See the
  [original IB Flex boundary comparison](../../src/reference/cases/flex/ibflex-protected/NOTICE.md)
  and the [transfer comparison](../../src/reference/cases/transfers/ibflex-position-transfer/ibflex-position-transfer.pp-0.90.0.json).

To qualify a new variant, follow the [verification guide](../contributing/verification.md#maintain-checks-and-reference-cases).
