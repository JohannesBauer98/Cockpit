# Liberty Vorsorge AG

The ten statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/libertyvorsorgeag/` and are available under the accompanying EPL-1.0. The expected values come from the installed original JAR.

The checks cover three purchases, four sales including repurchase, two distributions, and one capital gain. The importer records the capital gain as a dividend, as in the original. The checks also compare Valor identifiers, ex-dates, foreign currency amounts, levies, counterpart bookings, and two original cases with existing CHF-denominated securities.

Two statements contain extra spaces within words, currency codes, and identifiers. The structured parser handles these fields in their fragmented form. It preserves the presentation of security names used by the original. For FX sales, the parser checks the printed net conversion rate after deducting foreign currency costs. The comparison checks each gross, tax, and fee unit with its corresponding rounding.
