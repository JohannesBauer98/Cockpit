# Alpac Capital

The two statement texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/alpaccapital/`. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

The comparison runs the original `AlpacCapitalPDFExtractor` from the installed PP 0.90.0 JAR. It covers five USD security executions, including fractional shares, purchases, sales, and commissions. As in PP, the WKN field stores the nine-character US CUSIP. Vermögen uses the symbol as a new security's name when the statement omits the name.

Contradictory transactions, mismatched account currencies, reversals, and unassigned individual fees block the document import.
