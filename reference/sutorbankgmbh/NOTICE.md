# Sutor Bank und justTRADE

Die 33 öffentlichen Textauszüge stammen bytegleich aus Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/sutorbankgmbh/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`SutorBankGmbHPDFExtractor`. Die Prüfsummen der Eingaben, des JARs und der
Oracle stehen in der Ergebnisdatei. Der Originalvergleich liefert die
CoinGecko-Stammdaten für Bitcoin und Stellar lokal an den Originalextraktor.

- 29 Belege mit 239 Buchungen stimmen mit dem Original überein. Geprüft
  sind Wertpapier- und Kryptohandel, Sammelabrechnung, Fälligkeit,
  Dividenden, Vorabpauschale, Steuerausgleich und neun Depotberichtslayouts.
  Die Depotberichte enthalten Umschichtungen, Verkäufe zur Gebührentilgung,
  Ein- und Auszahlungen, Ausschüttungen, Steuern, Gebühren und eine
  Gebührenerstattung. Der ältere Depotbericht benennt Wertpapiere ohne
  Kennnummer. Die Depotberichte verwenden EUR-Buchungsbeträge, auch wenn
  der ausgewiesene Kurs in Fremdwährung notiert.
- Vier Belege mit sechs im Original nicht importierbaren Positionen
  bleiben vollständig gesperrt. Das betrifft einen Handelsstorno,
  unbewertete Depotüberträge, eine Kapitalveränderung und eine Übernahme.
  `coverage.json` führt die geprüften und gesperrten Belege einzeln auf.

Der Vergleich verwendet extrahierten Text und prüft Buchungen, XML-Rundreisen
und Sperren. Verwendet wird ein EUR-Konto, für Handelsbuchungen zusätzlich
ein Depot.

```sh
python3 tools/oracle/run-pdf.py sutorbankgmbh reference/sutorbankgmbh/*.txt
```
