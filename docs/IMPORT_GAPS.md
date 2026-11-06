# Import coverage and boundaries

Portfolio Performance 0.90.0 is the reference implementation. Each parser covers the layouts and fields exercised by the [factory inventory](../factory/features.json) and its linked comparisons. A preview can report explicit skips, unsupported variants, or inconsistencies. Resolve errors or deselect the failed file before applying a batch.

## XML, CSV, and IB Flex

| Format | Supported scope | Boundaries |
| --- | --- | --- |
| PP XML | Format 70 with relative and ID-based references, modeled portfolio data, and preserved unknown metadata | Lossy transformations and unrepresentable references are rejected. Refer to [Architecture](ARCHITECTURE.md) for preservation rules. |
| Transaction CSV | Quoted multiline fields, configurable column mappings and numeric formats, trades, cash bookings, deliveries, and explicit transfers | One main destination and, for transfers, a selected counterpart per file. Populated destination columns must resolve to those targets. Unsupported FX and capital actions block the preview. |
| Holdings CSV | Creates a purchase and matching cash debit per selected row, with optional historical quotes | One account and one portfolio per file. Account, booking, and security currency must agree. Possible duplicate pairs are initially deselected. |
| Security CSV | New securities and selected note, quote, date, and price limit updates | Identity and unrelated metadata are preserved. Empty cells leave fields unchanged. Unknown mappings and conflicting prices are rejected. |
| Quote CSV | Date and quote mappings, up to eight decimal places, and historical quote export | Each file belongs to a selected security. Conflicting duplicate dates are rejected. |
| XTB and Trade Republic CSV | Selected broker-native transaction exports | XTB cash operations require one account with the currency from the filename. Unbalanced internal XTB transfers and unresolved Trade Republic corrections are rejected. |
| Transaction CSV export | Readable journal rows with dates, amounts, currencies, shares, and notes | The export omits detail needed for a lossless round trip, including units and pair IDs. Use PP XML for interchange. |
| IB Flex trades | STK, ETF, BOND, OPT, FUND, WAR, IOPT, and FOP executions with supported fees, taxes, multipliers, and reversals | Unverified asset classes and foreign commission assignments are rejected. |
| IB Flex cash and actions | Selected cash bookings, SalesTax, equity corporate actions, and CASH trades with explicit currency-to-account mappings | One IB account per preview. Negative dividend corrections and Transfer, FxTransaction, OptionEAE, and SLBActivity sections are protected. |

### Explicit CSV FX and transfers

For the supported explicit FX modes, supply `gross`, `currencyGross`, and `exchangeRate` together. Multiply foreign gross by the rate to obtain gross in the booking currency. Buy and inbound delivery add costs to gross. Sell, outbound delivery, and dividends subtract costs. Same-currency inputs require a rate of 1 and consistent amounts. The parser rejects missing rates, contradictory amounts, unknown currency codes, and unsafe rounding. Account FX and fee or tax behavior vary by transaction type. The [explicit FX comparison](../reference/native-csv-explicit.comparison.json) records 298 financial matches and 33 protected modes across the 331 original extractor cases.

For cash transfers, OUT moves from the main account to the counterpart and IN moves in the opposite direction. Securities transfers follow the original mapping in the compared cases, with the main portfolio as source for both directions. The UI explains this behavior for IN. Use two distinct current targets. For cash transfers between currencies, provide explicit amounts, currencies, and a rate that reconcile. See the [transfer comparison](../reference/native-csv-transfers.comparison.json).

## PDF statement families

The [public PDF corpus](../reference/native-pdf-corpus.comparison.json) covers all 142 registered PP 0.90.0 adapter families within their measured scope. Its 2,535 text inputs include 2,137 financial matches, 18 explicit skips, one match against a separately checked upstream correction, and 379 protected variants. The report records the status and reason per fixture. PDF text extraction and parsing are separate stages, and text fixtures measure the parser.

- Comdirect and Commerzbank reconcile eligible tax documents after batch selection. Matching is scoped to the bank, security, and day. Ambiguous pairs block the selected batch.
- Deutsche Bank compares all 50 original text fixtures, including 36 financial matches and five pure skips. Nine protected variants remain. The anonymized sample balances do not establish full statement reconciliation. See the [Deutsche Bank comparison](../reference/native-deutschebank.comparison.json).
- Trade Republic compares 188 financial statements and five pure skips across 248 original fixtures. The [inventory](../reference/traderepublic-complete/inventory.json) separates original failures, unresolved original assignments, and document conflicts. Selected dividend corrections have a separate workflow requiring a unique existing booking and confirmation.
- Flatex/FinTechGroupBank covers selected EUR trades and income and measured USD/EUR cases. The [FX comparison](../reference/native-fintechgroupbank-fx.comparison.json) records the separate inverse-rate, division, and cent-rounding rules. Contradictory printed totals remain protected.

For a new layout, start with the bank's fixture and attribution directory under [reference](../reference/README.md). Check the same input against the pinned original JAR, including amounts, signs, currencies, counterpart IDs, and the full ordered fee, tax, and FX units. A missing or disputed financial value must remain visible in the preview.
