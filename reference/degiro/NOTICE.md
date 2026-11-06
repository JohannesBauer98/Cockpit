# DEGIRO reference statements

The 79 text files in `fixtures/` were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/degiro/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

The oracle runs the unchanged extractor from the installed JAR and checks the SHA-256 hashes of the JAR and Eclipse compiler. In a checkout with ECJ available locally, reproduce the comparison with `python3 reference/degiro/oracle/run-degiro-pdf.py`. The script reads public text documents, applies UTF-8 replacement for invalid byte sequences, and hashes the unmodified files. It runs without the app GUI.

The Swift check compares the public PDF text preview with these values, including accounts and securities portfolios, linked transactions, the order of amount components, and XML round trips. Vermögen uses the printed security names on four ADR or GDR fee transactions for which PP provides empty names. Amounts and security identifiers match.
