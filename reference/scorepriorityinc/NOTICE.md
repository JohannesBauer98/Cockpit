# Score Priority

Die vier öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (Commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
unter name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/scorepriorityinc/.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Die Ausgabe des installierten ScorePriorityIncPDFExtractor mit Prüfsummen
steht in original.pp-0.90.0.json. Drei Auszüge liefern zusammen 25 mit
dem Original abgeglichene Buchungen. Geprüft sind Käufe und Verkäufe,
Bardividenden und Barzuteilungen, Quellensteuern, eingehende Überweisungen
und Habenzinsen. Fortsetzungsseiten müssen zum gleichen Konto und
Auszugszeitraum gehören und fortlaufend nummeriert sein. Die separat
ausgewiesene noch nicht abgewickelte Order in AccountStatement02.txt
liegt außerhalb der Aktivitätstabelle. Die Buchungen
verwenden ein USD-Verrechnungskonto und für Wertpapierbewegungen ein Depot.

In AccountStatement01.txt heben sich die beiden Kapitalrückzahlungen
derselben CUSIP am selben Tag exakt auf. Sie erzeugen wie im Original
keine Buchung. Eine Kapitalrückzahlung ohne eindeutige Gegenzeile
sperrt den Beleg vollständig.

AccountStatement04.txt bleibt vollständig gesperrt. Das Original
kennzeichnet die Spin-off-Gebühr mit der verkürzten CUSIP 09609 als
fehlerhaft. Der separat gekennzeichnete abgeleitete Auszug unter
derived/ entfernt ausschließlich diese Zeile. Er belegt acht weitere
Buchungen mit dem Original-JAR und prüft insbesondere Einlieferungen
ohne Wert sowie die Spin-off-Gebühr mit vollständiger CUSIP.

~~~sh
python3 tools/oracle/run-pdf.py scorepriorityinc reference/scorepriorityinc/*.txt
python3 tools/oracle/run-pdf.py scorepriorityinc reference/scorepriorityinc/derived/*.txt
~~~
