# Morgan Stanley

Die acht öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/morganstanley/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`MorganStanleyPDFExtractor`. Die Prüfsummen der Eingaben, des JARs und
der Oracle stehen in der Ergebnisdatei. `coverage.json` führt die
geprüften und gesperrten Belege einzeln auf.

- Sieben Belege mit 17 Buchungen und drei dokumentierten Auslassungen
  stimmen mit dem Original überein. Geprüft sind Dividendenwiederanlage,
  die Freigabe von Mitarbeiteraktien mit Einlieferung zum Fair Market
  Value, der Verkauf einbehaltener Anteile und die Entnahme der
  ausgewiesenen Gesamtsteuer. Der Abgleich toleriert bei der
  ausgewiesenen Rundung des Restbetrags höchstens einen Cent. Neunstellige
  CUSIPs bleiben im WKN-Feld erhalten.
- Der Quartalsauszug importiert Bardividenden, Auszahlungen und
  Quellensteuerkorrekturen. Ausschüttungen mit zugeordneter Wiederanlage
  werden über den Einzelbeleg erfasst. Quellensteuern zur Bardividende
  werden als Einheit der Ausschüttung übernommen. Für Freigaben gilt
  der jeweilige Release Detail Report. Die Quartalsauszüge enthalten
  den Namen des Emittenten ohne Ticker oder CUSIP.
- `AccountSummary01.txt` bleibt wie im Original gesperrt. Für die
  vier ausgewiesenen Dividenden sind Einzelbelege erforderlich.

Die Prüfungen verwenden extrahierten Text und vergleichen die
Gegenbuchungen, XML-Rundreisen und Sperren bei widersprüchlichen
Angaben. Die geprüften Belege verwenden ein USD-Konto und für
Wertpapierbewegungen ein Depot.

```sh
python3 tools/oracle/run-pdf.py morganstanley reference/morganstanley/*.txt
```
