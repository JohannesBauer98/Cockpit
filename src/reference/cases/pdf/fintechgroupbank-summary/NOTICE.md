The statement text comes unchanged from the public `fintechgroupbank` PDF extractor tests in Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Copyright remains with Andreas Buchen and the Portfolio Performance contributors. See the [EPL-1.0 license](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` contains the results from the installed PP JAR. The fixtures cover EUR and USD trades, wrapped security names, repeated page headers, a tax disclosure that refers to a settled trade, separate tax refunds and a sale that settles as a debit after fees. The upstream file with a `_synthetic` suffix is a derived USD settlement with a EUR tax refund.

The original also imports `FlatExDegiroSammelabrechnung11.txt` using the purchase rate for a later sale. The sale states an EUR price and settlement without a rate for the USD security. The native preview protects the whole statement when it cannot verify that conversion.
