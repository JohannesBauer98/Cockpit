These unchanged statements come from the public Portfolio Performance 0.90.0 FinTechGroupBank PDF extractor tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Copyright remains with Andreas Buchen and the Portfolio Performance contributors. See the [EPL-1.0 license](../importers/LICENSE-PP.txt).

The [original results](original.pp-0.90.0.json) cover six cash tax debits for fund accumulations and one advance tax debit. Accumulation gross is non-cash information. Its quantity and per-unit amount are checked separately from the tax debit. The two statements with negative accumulation gross retain the original PP note's magnitude and show the printed negative amount in a preview warning.

The [existing-security cases](existing.pp-0.90.0.json) verify preservation of an existing EUR security on a USD accumulation statement and an existing USD security on an EUR accumulation statement. The original tax booking has no foreign-value unit in those two contexts.
