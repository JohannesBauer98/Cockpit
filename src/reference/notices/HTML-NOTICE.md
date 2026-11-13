# HTML quote fixture provenance

The three complete HTML examples in `html-table-fixtures.json` are unchanged copies of public Portfolio Performance tests.

- `HTMLTableQuoteFeedHistoricalSample.html`
- `HTMLTableQuoteFeedHistoricalSample2.html`
- `HTMLTableQuoteFeedNonHistoricalSample.html`

The examples come from the upstream quote-feed test directory at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. [Upstream tests](https://github.com/portfolio-performance/portfolio/tree/789cbb149c2d891d9c353dbac467a15f91e5890b/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/online/impl)

The original copyright notices apply under the [Eclipse Public License 1.0](../cases/pdf/LICENSE/LICENSE-PP.txt). Each original example has a SHA-256 digest and source commit in the fixture file. The other 38 cases are synthetic.

The oracle runs the original HTML parser from the installed PP 0.90.0 JAR with network access disabled. Time-only inputs use the recorded execution date. Native differences and comparison limits are recorded in [the HTML quote comparison](../cases/market/html-table/native-html-table.comparison.json).
