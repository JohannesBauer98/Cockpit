# Banque Pictet & Cie SA

Die sechs öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/pictetciegruppesa/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`PictetCieGruppeSAPDFExtractor`. Alle sechs Buchungen wurden verglichen.
Sie umfassen vier Käufe einschließlich einer prozentual notierten
Zeichnung, einen Verkauf und eine ordentliche Dividende. Der Vergleich
deckt die Steuer- und Gebührentypen, die Transaktionsreferenz und
zusammengezogene Textspalten der Abrechnungen ab.

Handelsbuchungen verwenden wie im Original die Auftragszeit. Die
Dividende verwendet den Buchungstag und behält den Ex-Tag. Zwei aus
`Kauf02.txt` abgeleitete Fälle bestätigen mit dem Original-JAR die
Zeitumrechnung von 12 Uhr morgens und 12 Uhr mittags.

Die Referenzen verwenden extrahierten Text in GBP und USD. Weitere
Beleglayouts, Fremdwährungsumrechnungen und vom Beleg abweichende
Stückzinsbehandlungen sind durch diese Prüfungen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py pictetciegruppesa reference/pictetciegruppesa/*.txt
```
