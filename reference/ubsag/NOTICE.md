# UBS Switzerland AG

Die 12 öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/ubsag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`UBSAGBankingAGPDFExtractor`. Verglichen wurden 12 Buchungen.

| Beleggruppe | Texte | Buchungen |
| --- | ---: | --- |
| UBS e-banking | 2 | 1 Kauf und 1 Verkauf |
| Börsenabrechnungen | 4 | 2 Käufe und 2 Verkäufe |
| Kapitalmaßnahmen | 3 | 3 Verkäufe aus Kapitalrückzahlung, Fusion oder Spitzenausgleich |
| Dividendenzahlungen | 2 | 2 Gutschriften |
| Depotführung | 1 | 1 Gebührenbuchung |

`existing-security.pp-0.90.0.json` enthält sieben Originalvergleiche
für bereits vorhandene Wertpapiere. Bewertungswährungen werden
berücksichtigt, wenn der Wechselkurs im Beleg ausgewiesen ist. Valor und
Börsenkürzel bleiben beim XML-Austausch erhalten.

Beim historischen Kaufbeleg `Kauf03.txt` prüft Vermögen die Umrechnung
mit dem Belegkurs. Es speichert den Kehrwert entsprechend der
Originalausgabe und zeigt diese Abweichung in der Vorschau. Bei der
Kapitalrückzahlung meldet die Vorschau die Übernahme als Verkauf mit
Stückzahl. Beim Spitzenausgleich meldet sie, dass Belegdatum und Valuta
in unterschiedlichen Jahren liegen.

Die Prüfungen verwenden extrahierten Text. Weitere Beleglayouts sind
durch diese Referenzen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py ubsag reference/ubsag/*.txt
PP_PDF_SECURITY_ISIN=LU0950674175 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py ubsag reference/ubsag/Kauf01.txt
```
