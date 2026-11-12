The two original text files are byte-for-byte copies from
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/wealthsimpleInvestmentsInc/`
in Portfolio Performance 0.90.0, commit `789cbb149c2d891d9c353dbac467a15f91e5890b`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

`synthetic-ticker-01.txt` and `synthetic-ticker-02.txt` add only the
synthetic ticker `QTIP` to the four original rows with missing tickers.
They demonstrate import with an explicit identifier and are counted
separately from the original statements. The adapter leaves tickers in
original rows unspecified where they cannot be read from that row.
