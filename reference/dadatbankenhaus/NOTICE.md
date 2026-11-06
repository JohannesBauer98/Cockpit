# DADAT

Die 37 öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/dadatbankenhaus/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`DADATBankenhausPDFExtractor`. Die Prüfsummen der Eingaben, des JARs
und der Oracle stehen in der Ergebnisdatei. `coverage.json` führt
die geprüften und gesperrten Belege einzeln auf.

- 29 öffentliche Belege mit 46 Buchungszeilen stimmen mit dem Original
  überein. Geprüft sind Einzelabrechnungen, Sparplankäufe, Verkäufe,
  Dividenden, Fremdwährungen, Gebühren, ausschüttungsgleiche Steuern,
  KESt-Verlustausgleich, Ein- und Auszahlungen, Umbuchung sowie
  Anleihen mit Prozentnotierung und Stückzinsen. Die Kontoauszüge
  werden anhand der Buchungszeilen ausgewertet.
- Acht Belege bleiben vollständig gesperrt. Der Storno enthält sieben
  vom Original abgewiesene Positionen. Kontoauszüge 09 und 20
  enthalten Sollzinsbelastungen, die das Original als Gutschrift
  einordnet. Kontoauszüge 18 und 19 ordnen eine eingehende Zahlung
  außerhalb der Buchungsperiode ein. Kontoauszug 28 weist eine
  Umbuchung im Januar 2025 aus, während das Original 2024 verwendet.
  Bei Dividenden 02 und 04 weicht das aus gerundeten EUR-Beträgen
  zurückgerechnete Fremdwährungsbrutto des Originals vom Beleg ab.
- Drei zusätzliche Originalproben prüfen fünf Buchungszeilen. Der
  abgeleitete Beleg `probes/UmbuchungEingang.txt` setzt den
  Eröffnungssaldo von Kontoauszug 28 in dasselbe Jahr wie die
  ausgewiesene Umbuchung. Zwei Originalbelege prüfen ein bereits
  in EUR geführtes Wertpapier bei Handel in Fremdwährung.

Die Tests verwenden extrahierten Text und prüfen unter anderem
XML-Rundreisen und Gegenbuchungen. Für die geprüften Belege wird
ein EUR-Konto verwendet, für Handel zusätzlich ein Depot. Umbuchungen
benötigen ein ausdrücklich gewähltes zweites EUR-Konto.

```sh
python3 tools/oracle/run-pdf.py dadatbankenhaus reference/dadatbankenhaus/*.txt
python3 tools/oracle/run-pdf.py dadatbankenhaus reference/dadatbankenhaus/probes/UmbuchungEingang.txt
PP_PDF_SECURITY_ISIN=US2561631068 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py dadatbankenhaus reference/dadatbankenhaus/Kontoauszug03.txt reference/dadatbankenhaus/Kontoauszug04.txt
```
