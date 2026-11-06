# WIR Bank Genossenschaft

Die 50 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/wirbank/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Der Vergleich umfasst 48 Buchungen aus 50 öffentlichen Belegen auf Deutsch, Englisch und Französisch. Er prüft 13 Käufe, fünf Verkäufe, sechs Dividenden, neun Steuerrückerstattungen, fünf Einzahlungen, sechs Zinsbuchungen und vier Gebührenbelastungen. Dabei sind VIAC Invest, die Säule 3a und die belegten Terzo-Layouts abgedeckt. Die Originaltests für 15 vorhandene CHF-Wertpapiere sind als zusätzliche JAR-Vergleiche enthalten.

`DividendeStorno01.txt` wird vollständig abgelehnt. Das Original markiert die Buchung als fehlerhaft. `Gebuehren03_English.txt` wird wie im Original mit Datum, Währung und Betrag null als übersprungen ausgewiesen.

Bei `Kauf01.txt` korrigiert der Adapter wie das Original den gedruckten umgerechneten Bruttobetrag um einen Rappen anhand des Nettobetrags und der ausgewiesenen Stempelsteuer. Die übrigen Beträge folgen der gedruckten Abrechnung. Bei einigen Belegen weicht der ausgewiesene Bruttobetrag vom Produkt aus gedrucktem Anteilspreis und Stückzahl ab. Der Parser prüft den Bruttobetrag anhand von Abzügen, Nettobetrag und gegebenenfalls Wechselkurs.
