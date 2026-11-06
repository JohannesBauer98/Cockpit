# Bourse Direct

Die sieben öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (Commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
unter name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/boursedirect/.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Die Ausgabe des installierten BourseDirectPDFExtractor mit Prüfsummen
steht in original.pp-0.90.0.json. Fünf öffentliche Belege liefern sechs
mit dem Original abgeglichene Buchungen. Sie enthalten Dividenden
einschließlich Steuern, eine Einzahlung, zwei USD-Verkäufe mit
EUR-Abrechnung und eine Depotgebühr. Die FX-Belege liefern Kurs,
Fremdwährungsbetrag, Gebühren und Steuer getrennt. Für den US-Coupon
ohne Wechselkurs legt das Original in einem leeren Bestand eine
EUR-Wertpapierposition an. Ein vorhandenes USD-Wertpapier mit dieser
ISIN erfordert einen Beleg mit belegtem Wechselkurs.

ReleveDeCompte01.txt und ReleveDeCompte02.txt bleiben vollständig
gesperrt. Sie weisen zusätzliche Bargeldbewegungen als INVESTISSEMENT
ESPECES aus, die das Original ohne Buchung übergeht. Im zweiten Auszug
wird die separate Finanztransaktionssteuer von 1,45 EUR im Original
dem Kauf zugeordnet, obwohl der ausgewiesene Nettobetrag bereits dem
Brutto zuzüglich Courtage entspricht. Der Beleg erlaubt deshalb keine
Übernahme der Finanzwerte nach der Originalregel.

Die getrennten abgeleiteten Testtexte unter derived/ belegen anhand
des Original-JARs drei Käufe ohne separate Bargeldbewegung und fünf
Käufe mit rechnerisch eindeutiger Finanztransaktionssteuer. Beide
Testtexte entfernen die Bargeldzeile. Der zweite setzt den Nettobetrag
des betroffenen Kaufs aus Brutto, Courtage und Steuer zusammen.
Die abgeleiteten Texte sind ergänzende Prüfungen und keine Originalauszüge.

~~~sh
python3 tools/oracle/run-pdf.py boursedirect reference/boursedirect/*.txt
python3 tools/oracle/run-pdf.py boursedirect reference/boursedirect/derived/*.txt
~~~
