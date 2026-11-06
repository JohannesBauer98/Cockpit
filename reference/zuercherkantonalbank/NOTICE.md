# Zürcher Kantonalbank

Die zwölf Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/zuercherkantonalbank/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Der Vergleich umfasst sechs Käufe, zwei Verkäufe und vier Ertragsabrechnungen. Geprüft sind auch Fondsausgabe und frankly-Zeichnung, Valorenkennungen ohne ISIN, Ex-Daten, die Reihenfolge von Steuer- und Gebühreneinheiten, Fremdwährungsbeträge und Gegenbuchungen. Bei der USD-Gutschrift bleibt der Buchungsbetrag wie im Original in USD. Der danach ausgewiesene Kurs gehört zu den Steuerinformationen. Bestehende Fonds mit eindeutiger Valorenkennung werden wiederverwendet.

Die native Prüfung sperrt Abrechnungen mit widersprüchlichen Netto-, Kurs- oder Tabellenbeträgen vollständig. Die tabellarische frankly-Variante umfasst eine eindeutig saldierte Zeichnungsposition je Dokument.
