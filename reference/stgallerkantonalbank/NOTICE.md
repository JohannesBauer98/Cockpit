# St.Galler Kantonalbank AG

Die acht Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/stgallerkantonalbank/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Geprüft sind drei Käufe, zwei Verkäufe und drei Barausschüttungen. Bei Handelsabrechnungen stimmen die Stückzahlen der Teilausführungen exakt mit der Abrechnung überein. Beim Bruttobetrag ist zwischen Einzelkursen und Gesamtkurs eine Rundungsabweichung bis 0,01 in der Handelswährung zulässig. Die Buchungszeit stammt wie im Original aus der ersten Ausführungszeile.

Der Ausschüttungsvergleich umfasst Ex-Daten, Quellensteuer, zusätzlichen Steuerrückbehalt sowie den inversen EUR/USD-Wechselkurs. Beim ADR-Beleg beruht der Ertrag wie im Original auf dem ausgewiesenen Bruttobetrag, weil der Satz pro Stück eine andere Bezugsbasis hat. Ein zusätzlicher Lauf mit bereits in EUR geführtem Wertpapier bestätigt die lokale Steuereinheit und die Wiederverwendung der ISIN.
