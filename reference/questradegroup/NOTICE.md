# Questrade

Die 13 öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (Commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
unter name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/questradegroup/.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Die Ausgabe des installierten QuestradeGroupPDFExtractor mit Prüfsummen
steht in original.pp-0.90.0.json. coverage.json erfasst jeden der 13 Belege.

- Zehn Belege liefern je eine mit dem Original abgeglichene Buchung.
  Geprüft sind CAD-Monatsauszüge mit Einzahlungen, Käufen und Dividenden
  sowie Einzelbestätigungen für einen USD-Kauf und einen CAD-Verkauf.
  Die Gegenbuchung verwendet das gewählte Verrechnungskonto in derselben
  Währung. Handelsnummern und Ausschüttungsstichtage bleiben als Notiz
  erhalten. Wenn das Original nur den Ticker ausweist, dient dieser als
  Anzeigename für das neu angelegte Wertpapier.
- Buy03.txt und Buy06.txt werden vollständig zurückgehalten. Stückzahl
  und Kurs ergeben gegenüber dem gedruckten Bruttobetrag CAD 1,00
  beziehungsweise CAD 0,10 Differenz. Der Originalparser übernimmt
  jeweils den ausgewiesenen Nettobetrag.
- Buy07.txt bleibt wie im Original vollständig zurückgehalten.
  Der offene Kauf außerhalb der eigentlichen Transaktionstabelle
  enthält keine eindeutige Währungszuordnung.
- Weitere Monatsauszugsbuchungen, belegte USD-Buchungen in der
  Monatstabelle, offene Geschäfte und Bestätigungen mit Zinsen
  bleiben geschützt. Für aktive Bestätigungsseiten muss das
  Brokerkonto eindeutig sein und die ausgewiesenen Summen müssen
  zu den Detailzeilen passen.

Der Abgleich prüft extrahierten Text, Finanzwerte, Gegenbuchungen,
XML-Rundreisen und Sperren bei widersprüchlichen Angaben.

~~~sh
python3 tools/oracle/run-pdf.py questradegroup reference/questradegroup/*.txt
~~~
