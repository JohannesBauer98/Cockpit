# Onvista-Originalbelege und native Regeln

Die 86 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlich veröffentlichten Tests von Portfolio Performance, Tag 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`:
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/onvista/`.

Die native Implementierung leitet ihre Regeln aus `name.abuchen.portfolio/src/name/abuchen/portfolio/datatransfer/pdf/OnvistaPDFExtractor.java` und `ExtrExchangeRate` ab. Originalprojekt: https://github.com/portfolio-performance/portfolio . Copyright der ursprünglichen Autoren; Lizenz EPL-1.0 (beiliegende `LICENSE`). Keine privaten Nutzerbelege enthalten.

Die JSON-Goldens wurden mit dem unveränderten installierten `name.abuchen.portfolio_0.90.0.jar` ausgeführt. Der reine Entwicklungsharness setzt die Originalklassen ein; keine Java-Laufzeitabhängigkeit der nativen App. Bytehashes, UTF-8-Ersatzdecodierung und Ausführungszeit sind jeweils enthalten. Der Originalharness dieser Ausführung wird als Quellsnapshot mitgeliefert.

Das Inventar zählt 67 Belege mit exakt verglichenen Buchungen, drei Belege mit Originalhinweisen ohne Buchung und 16 vollständig abgewiesene Belege. Portfolio Performance markiert 14 dieser 16 Belege als nicht importierbar. Zwei Kontoauszüge enthalten jeweils eine unbeschriftete Geldzeile, die Portfolio Performance auslässt. Vermögen weist diese Auszüge vollständig ab. Der Vergleich verwendet Textbelege und deckt die im Korpus enthaltenen Layouts ab.
