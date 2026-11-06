# Hello Bank

Die 13 öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (Commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
unter name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/hellobank/.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Die Ausgabe des installierten HelloBankPDFExtractor mit Prüfsummen steht
in original.pp-0.90.0.json. Zwölf öffentliche Belege liefern zwölf
mit dem Original abgeglichene Buchungen. Geprüft sind Käufe, Käufe
aus Daueraufträgen, Verkäufe, Dividenden mit Ex-Tag und freie Einlieferungen
mit steuerlichem Anschaffungswert. Wertpapierabrechnungen verwenden ein
EUR-Verrechnungskonto. Fremdwährungsfälle umfassen NOK, USD, GBP und AUD.
Die Abrechnung mit wiederholten USD/EUR-Umrechnungen in Dividende04.txt
prüft die Zwischenbeträge mit einem Cent Rundungstoleranz. Ausgewiesenes
Netto, Brutto, Gebühren und Steuern müssen sich centgenau abstimmen lassen.

Dividende05.txt bleibt vollständig gesperrt. Der Beleg weist einen
Devisenkurs vom 30.12.2019 und die Valuta 15.5.2017 aus. Im Fuß steht
zusätzlich ein anderer Devisenkurs vom 12.5.2017. Der separat
gekennzeichnete abgeleitete Testbeleg unter derived/ gleicht
Abrechnungsdatum, Kursreferenz und den informativen Steuerblock mit dem
ursprünglichen Valutadatum und den ausgewiesenen Ertragsbeträgen ab.
Er bestätigt die Ertragsvariante mit demselben Original-JAR.

~~~sh
python3 tools/oracle/run-pdf.py hellobank reference/hellobank/*.txt
python3 tools/oracle/run-pdf.py hellobank reference/hellobank/derived/*.txt
~~~
