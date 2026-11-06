# Trading 212

Die drei Aktivitätsauszüge sind bytegleiche Kopien der öffentlichen
Textbelege von Portfolio Performance 0.90.0 (Commit
`789cbb149c2d891d9c353dbac467a15f91e5890b`) aus
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/trading212/`.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`Trading212PDFExtractor`. Verglichen werden alle 50 Buchungen, darunter
Ausführungen, einbehaltene Steuern, eigenständige Steuererstattungen,
Zinsen, Einzahlungen und Kartenkäufe. Der dritte Auszug enthält außerdem
sechs Zeilen für Währungsumtausch und Nullgebühren. Die Vorschau weist
auf die separate Abstimmung dieser Zeilen hin.

Der geprüfte Handel verwendet dieselbe Währung für Instrument und
Abrechnung, einen Devisenkurs von eins sowie leere Gebührenspalten.
Für Dividenden und CFD-Buchungen fehlt ein öffentlicher Buchungsbeleg.
