# Raisin Bank AG

Die sieben Textbelege stammen bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/raisinbankag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. Die Lizenz liegt unter
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

Die Originaldateien mit Endung `.pp-0.90.0.json` stammen aus einem Lauf mit
dem installierten JAR und `RaisinBankAGPDFExtractor`. Die Prüfsummen der
Eingaben und der Oracle stehen in den Ergebnisdateien. Der zusätzliche
Prüffall `probes/VorabpauschaleOhneBelastung.txt` ändert in der ersten Vorlage
die ausgewiesene Steuerbelastung und ihre beiden Komponenten auf null.

Der dokumentierte Umfang umfasst zwei Käufe, einen Verkauf, zwei Ausschüttungen
und zwei Vorabpauschalen. Bei der Ausschüttung in Fremdwährung sind
Bruttobetrag, Kehrkurs und die Reihenfolge der Steuerpositionen verglichen.
Bei der gleichwährungsigen Ausschüttung weicht der Positionswert um einen
Cent vom separat angegebenen Brutto ab. Die Buchung folgt dem im Beleg
ausgewiesenen Brutto und der darauf abgestimmten Nettogutschrift. Nichtnullige
ausländische Quellensteuer und Korrekturbelege sind in diesem Umfang gesperrt.

Die Originalwerte lassen sich nach der Registrierung des Adapters reproduzieren.

```sh
python3 tools/oracle/run-pdf.py raisinbankag reference/raisinbankag/*.txt
python3 tools/oracle/run-pdf.py raisinbankag reference/raisinbankag/probes/*.txt
```
