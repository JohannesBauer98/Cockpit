# DekaBank

Die 53 öffentlichen Textauszüge stammen bytegleich aus Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/dekabank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`DekaBankPDFExtractor`. Die Prüfsummen der Eingaben, des JARs und der
Oracle stehen in der Ergebnisdatei. `coverage.json` unterscheidet
vollständig verglichene Belege von atomar gesperrten Belegen.

- 26 Tagesauszüge mit 105 Buchungen stimmen mit dem Original überein.
  Geprüft sind Kauf und Verkauf, Lastschrift, Tausch, Ausschüttung,
  Wiederanlage, Steuern, der aus dem ausgewiesenen Anteilpreis berechnete
  Ausgabeaufschlag und ein Fremdwährungstausch mit belegtem Bruttobetrag.
  Tagesauszug 26 enthält sieben Auslieferungen ohne bewerteten Einstand,
  die das Original als nicht importierbar meldet. Der gesamte Beleg bleibt
  gesperrt.
- Acht Quartals- und Jahresberichte mit 91 Buchungen stimmen mit dem
  Original überein. Geprüft sind Kauf und Verkauf, Lastschrift,
  Zulagenzahlung und -rückforderung, Steuererstattung als bewertete
  Einlieferung, Depotpreis mit und ohne Anteilsverkauf und
  Ausschüttung mit Wiederanlage im Einzeldepot bei abgeglichenem Bestand.
- 18 weitere Quartals- und Jahresberichte bleiben gesperrt. Dazu gehören
  Stornos, historische Thesaurierungen und Steuerzeilen, abweichende
  Depotpreisangaben, komplexe Vorsorgeverträge und Belege, bei denen
  Anteilbewegungen, Wertpapier oder Buchungstyp nicht eindeutig belegt sind.

Für die geprüften Belege wird ein EUR-Konto verwendet, für Depotbuchungen
zusätzlich ein Depot. Der Vergleich verwendet extrahierten Text und prüft
die Buchungen, ihre XML-Rundreise sowie die Sperren im Fehlerfall.

```sh
python3 tools/oracle/run-pdf.py dekabank reference/dekabank/*.txt
```
