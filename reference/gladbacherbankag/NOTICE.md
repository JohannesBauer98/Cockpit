# Gladbacher Bank AG

Die vier öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/gladbacherbankag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`GladbacherBankAGPDFExtractor` für Kauf, zwei Verkäufe und eine Bardividende.
Kauf, erster Verkauf und Dividende stimmen im nativen Vergleich mit der
Referenz überein. `existing-security.pp-0.90.0.json` dokumentiert den
zusätzlichen Vergleich der Dividende bei vorhandenem EUR-Wertpapier.

`Verkauf02.txt` bleibt in der nativen Vorschau gesperrt. Der Beleg weist
2.184,60 EUR brutto aus. Das Original-JAR erfasst die anrechenbare
Quellensteuer von 35,23 EUR als zusätzlichen Abzug und kommt damit bei
gleicher Gutschrift auf ein rechnerisches Brutto von 2.219,83 EUR.
Ein abgeleiteter Prüffall ohne diese Quellensteuerzeile stimmt im JAR und
im nativen Import mit dem ausgewiesenen Brutto überein. Ein zweiter
abgeleiteter Fall bestätigt die Quellensteuerbehandlung bei einer
Dividende mit ausschließlich anrechenbarer Quellensteuer.

Die Referenzen prüfen extrahierten Text. Weitere Beleglayouts,
Geschäftsarten und Währungskombinationen sind durch diesen Vergleich offen.

```sh
python3 tools/oracle/run-pdf.py gladbacherbankag reference/gladbacherbankag/*.txt
PP_PDF_SECURITY_ISIN=US0311001004 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py gladbacherbankag reference/gladbacherbankag/Dividende01.txt
```
