# apoBank

Die drei öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/apobank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`ApoBankPDFExtractor` für Kauf, Fremdwährungsverkauf und Bardividende.
Der Vergleich umfasst Teilstücke, Kurswert, Devisenumrechnung, Steuerabzug
einschließlich Nullpositionen, Ex-Tag und die Referenz der ersten Seite
bei mehrseitigen Belegen.

`existing-security.pp-0.90.0.json` enthält den Vergleich für den
Fremdwährungsverkauf mit bereits vorhandenem EUR-Wertpapier. Ein
abgeleiteter Prüffall bestätigt die Originalumrechnung bei einem Cent
Differenz zum gedruckten Fremdwährungsbetrag. Die Prüfung des Kaufkurses
berücksichtigt die im Beleg angezeigte Preisgenauigkeit.

Die Referenzen verwenden extrahierten Text. Weitere Beleglayouts,
Fremdwährungskäufe und Ertragsumrechnungen sind durch diese Prüfungen
nicht belegt.

```sh
python3 tools/oracle/run-pdf.py apobank reference/apobank/*.txt
PP_PDF_SECURITY_ISIN=IE000CFH1JX2 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py apobank reference/apobank/Verkauf01.txt
```
