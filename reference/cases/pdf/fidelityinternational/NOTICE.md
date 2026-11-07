# Fidelity International

The five statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/fidelityinternational/` and are available under the accompanying EPL-1.0.

The expected values come from the installed PP 0.90.0 JAR. The original comparison covers twelve USD purchases and sales from stock plan documents and multipage trade confirmations. The CUSIP appears in the WKN field, as in PP. Reference numbers, order numbers, fractional shares, and stated fees are preserved.
