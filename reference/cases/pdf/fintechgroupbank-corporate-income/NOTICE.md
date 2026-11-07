These unchanged statements come from the public Portfolio Performance 0.90.0 FinTechGroupBank PDF extractor tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Copyright remains with Andreas Buchen and the Portfolio Performance contributors. See the [EPL-1.0 license](../importers/LICENSE-PP.txt).

The [original results](original.pp-0.90.0.json) cover an EUR 0.37 reinvestment fee, a stock dividend with reinvestment and separate tax debit, and an EUR 8.21 interest charge on a quarterly account closing. The native checks preserve the original dates, amounts, quantities, security references, notes and ordered units. Names use the parser's usual collapsed whitespace.

The stock dividend records a funded EUR 135 purchase of three received shares and an equal dividend on the original 178 shares, plus the separate EUR 37.54 tax debit. The whole-share allocation, unit price and full tax breakdown must reconcile. All four native transaction rows are selected together. The cash movement equals the printed tax debit. Existing security currencies beyond the printed EUR require separate evidence.

The account closing checks its dated opening and closing balances, period, interest row, interest total and settlement. Its measured scope is an EUR debit with zero withheld tax. The anonymized word `nFm` on the opening-balance label is preserved and recognized alongside `zum`.

The [existing-security result](existing.pp-0.90.0.json) verifies the reinvestment fee with an existing USD security. The fee retains that identity and has no foreign-value unit, matching the original JAR.
