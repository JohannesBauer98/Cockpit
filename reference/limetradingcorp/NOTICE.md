# Lime Trading

Die zwei öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (Commit 789cbb149c2d891d9c353dbac467a15f91e5890b)
unter name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/limetradingcorp/.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Die Ausgabe des installierten LimeTradingCorpPDFExtractor mit Prüfsummen
steht in original.pp-0.90.0.json. Beide öffentlichen Auszüge liefern
zusammen 17 abgeglichene Buchungen. Geprüft sind Wertpapierkäufe und
-verkäufe, Bardividenden und Partnerausschüttungen mit Quellensteuer,
Steuererstattungen zum Periodenende, Einzahlungen per Überweisung und
Habenzinsen. Das Original führt die neunstellige CUSIP im WKN-Feld.
Für Käufe und Verkäufe wird der ausgewiesene Nettoabrechnungsbetrag
übernommen. Der Marktpreis dient einer Plausibilitätsprüfung.

Der separat gekennzeichnete abgeleitete Beleg unter derived/ prüft anhand
der in der gepinnten Originalquelle dokumentierten Layouts zusätzlich
eine Einlieferung ohne angegebenen Wert, eine Spin-off-Gebühr und eine
Barzuteilung. Die drei Buchungen wurden mit demselben Original-JAR
abgeglichen. Der Beleg gehört zum ergänzenden nativen Check.

Buchungen stammen aus der eindeutig abgegrenzten Aktivitätstabelle.
Die zweite öffentliche Vorlage trägt auf Übersichtsseiten abweichende
anonymisierte Kontonummern. Für den Import zählt die einzige
Aktivitätsseite mit ihrer eigenen Kontonummer und dem Auszugszeitraum.
Mehrdeutige Aktivitätsabschnitte, unbekannte Buchungen und Quellensteuern
ohne dieselbe CUSIP und dasselbe Datum wie die zugehörige Ausschüttung
halten den Beleg vollständig zurück. Die Buchungen verwenden ein
USD-Verrechnungskonto und für Wertpapierbewegungen ein Depot.

~~~sh
python3 tools/oracle/run-pdf.py limetradingcorp reference/limetradingcorp/*.txt
python3 tools/oracle/run-pdf.py limetradingcorp reference/limetradingcorp/derived/JournalLayouts.txt
~~~
