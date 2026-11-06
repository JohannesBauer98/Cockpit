# Tiger Brokers (Singapore)

Die elf öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/tigerbrokerspteltd/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`TigerBrokersPteLtdPDFExtractor` für alle elf Belege. Die Prüfsummen
der Eingaben, des JARs und der Oracle stehen in der Ergebnisdatei.
`coverage.json` führt die geprüften und gesperrten Belege einzeln auf.

- Vier öffentliche Auszüge mit acht Buchungen stimmen mit dem Original
  überein. Geprüft sind Käufe mit Gebühren und bezahlte Dividenden mit
  Quellensteuer, einschließlich der umgebrochenen Tabellen ab Ende 2024.
  Bei diesen Tabellen werden Ausschüttungsabgrenzungen anhand ihrer
  ausgewiesenen Phase von Zahlungen unterschieden.
- Sieben öffentliche Auszüge bleiben vollständig gesperrt. Bei den
  älteren Formaten 01, 04, 05, 06, 07 und 08 berechnet das Original
  Dividendenstückzahlen aus einem zuvor auf Cent gerundeten Betrag
  je Anteil. Dadurch entstehen Abweichungen zu den ausgewiesenen
  Angaben. In 01 und 04 fehlt außerdem die separat ausgewiesene
  Abwicklungsgebühr im Originalzahlbetrag. In 04 überspringt das
  Original zwei Einzahlungen. In 11 fehlt im Original der sichtbare
  zweite Kauf vom 8. April 2025.
- Fünf abgeleitete Proben mit sieben Buchungen belegen zusätzliche
  Varianten. Die Probe aus Auszug 01 übernimmt die beiden Einzahlungen
  und den ersten Kauf. Sie setzt die Abwicklungsgebühr für den positiven
  Vergleich auf null. Die Proben aus 05, 07 und 08 isolieren die jeweilige
  Handelstabelle. Die Probe aus 06 übernimmt die einzeln ausgewiesene
  Quellensteuererstattung. Alle fünf Proben wurden im Original-JAR
  ausgeführt. Sie befinden sich unter `probes/`.

Die automatisierten Prüfungen verwenden extrahierten Text und prüfen
Gegenbuchungen, XML-Rundreisen und Sperren bei widersprüchlichen
Angaben. Die Belege verwenden ein USD-Konto und für Käufe ein Depot.

```sh
python3 tools/oracle/run-pdf.py tigerbrokerspteltd reference/tigerbrokerspteltd/*.txt
python3 tools/oracle/run-pdf.py tigerbrokerspteltd reference/tigerbrokerspteltd/probes/*.txt
```
