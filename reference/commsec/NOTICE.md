# CommSec

The three statement texts in `fixtures/` were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/commsec/`. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

The expected values come from the installed PP 0.90.0 JAR. Two purchases and one sale in AUD were verified, including the order of fee and tax units. The original records the full brokerage fee inclusive of GST and also records the included GST as a separate tax unit. The gross derived from net and transaction units can therefore differ from the printed trade value. The preview explains the difference. The import reconciles printed net against the trade value and GST-inclusive brokerage fee.
