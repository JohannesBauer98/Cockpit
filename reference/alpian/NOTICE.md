# Alpian

Die neun öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/alpian/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`AlpianPDFExtractor`. Die Prüfsummen der Eingaben, des JARs und der
Oracle stehen in der Ergebnisdatei. `coverage.json` führt die
geprüften und gesperrten Belege einzeln auf.

- Sieben öffentliche Belege mit neun Buchungen stimmen mit dem Original
  überein. Geprüft sind Käufe und Verkäufe, Dividende mit Quellensteuer
  und Ex-Tag, Gebühren und Kontoein- und -ausgänge. Bei EUR-Handel mit
  CHF-Verrechnung wird der Wechselkurs aus den beiden Nettobeträgen
  abgeleitet. Ausführungszeit, Steuern und Bruttobeträge sind Teil des
  Vergleichs.
- Beide Portfolioübersichten mit 13 im Original nicht importierbaren
  Positionen bleiben vollständig gesperrt. Für die darin aufgeführten
  Buchungen verweist das Original auf die jeweiligen Einzelbelege.
- Vier zusätzliche Originalproben prüfen sechs Buchungen. Die
  Gebührengutschrift kehrt den Wortlaut des öffentlichen Gebührenbelegs
  um und ergänzt ein Minuszeichen. Der Kontoauszug über den Jahreswechsel
  übernimmt die Beträge des öffentlichen Kontoauszugs und passt
  Auszugszeitraum, Buchungs- und Valutadaten an. Zwei Originalbelege
  prüfen die Wiederverwendung eines bereits in CHF geführten Wertpapiers.

Die automatisierten Prüfungen verwenden extrahierten Text. Sie prüfen
Buchungen, XML-Rundreisen, Gegenbuchungen und Sperren bei widersprüchlichen
Beträgen, Daten oder Konten. Für die geprüften Belege wird ein CHF-Konto
verwendet, für Handelsbuchungen zusätzlich ein Depot.

```sh
python3 tools/oracle/run-pdf.py alpian reference/alpian/*.txt
python3 tools/oracle/run-pdf.py alpian reference/alpian/probes/*.txt
PP_PDF_SECURITY_ISIN=IE00B4K48X80 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py alpian reference/alpian/Kauf01.txt reference/alpian/Verkauf01.txt
```
