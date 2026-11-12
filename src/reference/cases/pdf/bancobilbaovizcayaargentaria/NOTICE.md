# Banco Bilbao Vizcaya Argentaria

The seven public statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bancobilbaovizcayaargentaria/`. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

The compared layouts cover EUR fund subscriptions and redemptions, USD dividends settled in EUR including zero payouts, and a four-item custody fee invoice. An additional original comparison uses a security already denominated in EUR.

The original stock statements are blocked in full because fee totals and net amounts disagree. The EUR 1,854.38 purchase excludes the printed EUR 8.13 FX fee. The EUR 1,081.36 sale credit accounts for only EUR 19.35 of the EUR 24.23 printed costs.

The separately marked variants in `derived/` correct the purchase net to EUR 1,862.51 and adjust the excluded FX fee and cost total for the sale. Both variants were compared again with the original JAR.
