# Debitum Investments

Die beiden Textauszüge stammen bytegleich aus Portfolio Performance 0.90.0
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/debituminvestments/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0.
Die Lizenz liegt unter [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

Die Originaldateien mit der Endung `.pp-0.90.0.json` stammen aus Läufen
mit dem installierten JAR und `DebitumInvestmentsPDFExtractor`. Zwei
synthetische Auszüge in `probes/` ergänzen den Vergleich um fehlende
Quellensteuer und um eine Zinszeile ohne Betrag.

Der Import bildet Summen zum letzten Tag des Berichtszeitraums ab.
Bonus und ausgezahlte Zinsen bilden gemeinsam die Ertragsbuchung. Die
einbehaltene Steuer bleibt als Einheit erhalten. Ausgewiesene null Euro
erzeugen übersprungene Positionen wie im Original. Anlagebeträge und
Tilgungen sind in diesen Auszügen Sammelwerte ohne einzelne Buchungstermine.
Die Vorschau weist auf ihre Auslassung hin. Ein öffentlicher Auszug hat
eine sichtbare Abweichung von zwei Cent zum ausgewiesenen Endsaldo.

Mit Registrierung des Adapters sind die Originalausgaben erneut ausführbar.

```sh
python3 tools/oracle/run-pdf.py debituminvestments reference/debituminvestments/*.txt
python3 tools/oracle/run-pdf.py debituminvestments reference/debituminvestments/probes/*.txt
```
