# Upvest

The three text statements in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/upvest/` and are covered by the accompanying EPL-1.0.

The expected values come from the installed PP 0.90.0 JAR. The comparison covers one purchase and two sales in EUR, including statement numbers and explicit zero taxes. As in PP, the German section of a bilingual statement is booked once. The printed trade value takes precedence because the displayed per-share price may be rounded.
