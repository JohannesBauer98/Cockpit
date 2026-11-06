# PostFinance AG

Die 32 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/postfinance/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR. Die mitgelieferte Fassung des Oracle-Treibers liest zusätzlich das Kürzel des vom Original angelegten Wertpapiers aus.

Für 26 öffentliche Belege stimmen 37 Buchungen mit dem Original überein. Geprüft sind zehn Wertpapier-Handelsabrechnungen, ein BTC-Kauf, fünf Ertragsbelege, zwei Zahlungsavis, drei Gebührenbelege, vier Zinsabschlüsse und ein vollständiger CHF-Kontoauszug. Die Handelsvergleiche schließen Fremdwährungskurse, Steuern, Gebühren und Gegenbuchungen ein. Bei älteren CHF-Fremdwährungsabrechnungen folgt die Brutto-Unit dem abgestimmten Nettobetrag und den umgerechneten Abzügen. Der Abstand zum ausgedruckten Kurswert bleibt auf fünf Rappen begrenzt.

Sechs öffentliche Kontoauszüge sind atomar gesperrt.

- `Kontoauszug01.txt`, `Kontoauszug04.txt` und `Kontoauszug06.txt` enthalten jeweils nur die erste von mehreren ausgewiesenen Seiten.
- `Kontoauszug03.txt` enthält Buchungsbeträge, die dem gedruckten Zwischensaldo widersprechen.
- `Kontoauszug05MitTwintKauf.txt` enthält Auszugzeilen für Fondsausschüttungen und -zeichnungen ohne Zuordnung zu einem Wertpapier. Das Original lässt diese Beträge in seiner Buchungsausgabe aus.
- `Kontoauszug7MitPFPay.txt` endet ohne gedruckten Schlusssaldo.

Synthetisch vervollständigte Google-Pay- und PF-Pay-Auszüge sowie ein saldierter TWINT-Prüffall vergleichen die Kartenbuchungen separat mit den Originalwerten.
