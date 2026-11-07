# Ford Money

`fixtures/Kontoauszug01.txt` is a byte-for-byte copy of a public Portfolio Performance 0.90.0 test at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. It comes from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/fordmoney/` and is available under the accompanying EPL-1.0. `KontoauszugKirchensteuer.synthetic.txt` is a derived check that adds church tax.

The expected values come from the installed PP 0.90.0 JAR. The comparison covers a credit, a transfer, and an interest booking with ordered tax components. The parser reconciles the interest summary with its interest and tax booking lines. The opening and closing balances of the public example differ from the calculated balances and are outside the comparison.
