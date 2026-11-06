# Firstrade Securities Inc.

Die drei Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/firstradesecuritiesinc/` und stehen unter der beiliegenden EPL-1.0.

Die Sollwerte stammen aus dem installierten PP-0.90.0-JAR. Die drei Belege decken einen ETF-Kauf, einen Aktien-Leerverkauf und einen Optionsverkauf ab. Wie PP übernimmt Vermögen die Valuta als Buchungsdatum. Die CUSIP oder die Optionskennung steht im WKN-Feld. Eine Option erhält anhand ihrer Kontraktkennung einen separaten Wertpapiereintrag, wenn bereits eine Aktie desselben Symbols vorhanden ist.
