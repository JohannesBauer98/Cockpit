# Revolut

Die fünf Textbelege sind bytegleiche Kopien der öffentlichen Tests von
Portfolio Performance 0.90.0 (Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`)
aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/revolutltd/`.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält den Vergleich mit dem installierten
`RevolutLtdPDFExtractor`. Abgedeckt sind der ältere USD-Kontoauszug,
moderne Kontoauszüge mit Kauf, Verkauf, Dividende, Einzahlung und
Robo-Verwaltungsgebühr sowie die Kaufbestätigung mit Abrechnungsbetrag.
Die Vorschau meldet Differenzen zwischen den ausgewiesenen
Kassenbeständen und den Bewegungen der modernen Auszüge. Beim älteren
Auszug entspricht der Buchungsbetrag der ausgewiesenen Kontobelastung.
Die Differenz zum Ausführungskurs ist dort nicht aufgeschlüsselt.

Die ältere Verkaufsbestätigung enthält nur einen Stückpreis und keinen
Gesamtbetrag. Das Original-JAR bucht den Stückpreis als Gesamtbetrag.
Der native Import sperrt diesen Beleg vollständig.
