These unchanged statements come from the public Portfolio Performance 0.90.0 FinTechGroupBank PDF extractor tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Copyright remains with Andreas Buchen and the Portfolio Performance contributors. See the [EPL-1.0 license](../importers/LICENSE-PP.txt).

The [original results](original.pp-0.90.0.json) cover three reconciled percentage-quoted bond purchases and one protected statement. The native importer represents the nominal divided by 100 as shares, validates the percentage price and conversion against the market value, and includes accrued interest in the acquisition gross. USD gross and refund units preserve the original conversion and rounding. The EUR cash debit must reconcile with market value, accrued interest, charges and any separate tax refund. The purchase and refund are selected together.

`FlatExDegiroKauf01.txt` remains protected. Its EUR 1,000 nominal at 92.25 percent yields EUR 922.50, while the statement prints EUR 1,690.00 market value. The original JAR emits a purchase despite that discrepancy.

The [existing-security results](existing.pp-0.90.0.json) verify both USD nominal purchases with an existing EUR security. Both retain the existing identity and omit the foreign-value units, including the refund unit, as the original JAR does. A third security currency requires separate conversion evidence.
