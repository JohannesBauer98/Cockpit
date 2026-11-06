# Renault Bank direkt

Die 13 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/renaultbankdirekt/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Die Prüfung umfasst Ein- und Auszahlungen, Zinsen und Zinsabschlüsse in drei Kontoauszugslayouts. Wie im Original verwendet der Adapter den Buchungstag, weil die ausgewiesene Valuta beispielsweise den 30.02. enthalten kann. Im Layout mit fortlaufenden Salden rechnet der Adapter Steuern bei eindeutig zugeordneten Habenzinsen als Steuer-Units ab.

Drei Originalbelege bleiben gesperrt. Bei `Kontoauszug06.txt` passen die fortlaufenden Salden nicht zu den Buchungen. Die abgeleitete Variante `KontoauszugBonusUndSteuer.txt` korrigiert ausschließlich die Salden und weist vier übereinstimmende Buchungen nach. Bei `Kontoauszug10.txt` erfasst das Original dasselbe Storno sowohl als Entnahme als auch als fehlgeschlagene Zinskorrektur. Bei `Kontoauszug13.txt` belastet das Original 0,72 EUR Steuer doppelt, einmal als Entnahmen und einmal im Nettozins.
