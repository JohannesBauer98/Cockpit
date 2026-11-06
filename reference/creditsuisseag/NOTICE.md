# Credit Suisse AG

Die sechs öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/creditsuisseag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`CreditSuisseAGPDFExtractor`. Bei fünf Belegen stimmen sieben
Buchungen überein. Dazu gehören Aktien- und Anleihekäufe, ein
Aktienverkauf, Dividende, Semesterzinsen und zwei separate
Gebührenrückvergütungen für Internet-Vergünstigungen.

`Verkauf02.txt` sperrt die native Übernahme. Die ausgewiesene
Gutschrift von 111.673,83 USD enthält die Internet-Vergünstigung
bereits. Das Original erzeugt einen Verkauf über 111.718,52 USD und
zusätzlich eine Gebührenrückvergütung über 44,69 USD. Zusammen wären
das 111.763,21 USD. Die Vorschau meldet den Widerspruch und verlangt
eine manuelle Erfassung.

Bei `Kauf01.txt` enthält der Kontobetrag 2,00 USD Auslandskosten. Die
Originalausgabe weist sie im Handelsbrutto aus. Die native Vorschau
meldet das und übernimmt dieselben Beträge und Kosteneinheiten. Eine
abgeleitete Variante mit der Bezeichnung „Kosten und Abgaben“ bestätigt
im Original-JAR und im Swift-Check die Übernahme einer separaten
Gebühreneinheit.

Die Prüfungen verwenden extrahierten Text in USD und EUR. Weitere
Beleglayouts und Fremdwährungsumrechnungen sind durch die Referenzen
nicht belegt.

```sh
python3 tools/oracle/run-pdf.py creditsuisseag reference/creditsuisseag/*.txt
```
