# Trade Republic: vollständiges öffentliches Originalinventar

Alle 248 Textfixtures in `fixtures/` sind unveränderte Bytekopien aus Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, Pfad `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/traderepublic/`.

Originalprojekt: https://github.com/portfolio-performance/portfolio . Copyright der ursprünglichen Autoren; EPL-1.0, siehe `LICENSE`. Keine privaten Nutzerbelege enthalten. Native Regeln leiten sich aus `TradeRepublicPDFExtractor.java` derselben Version ab.

`original.pp-0.90.0.json` enthält die tatsächliche Ausführung aller 248 Originalfälle mit unverändertem installiertem JAR. Der verwendete Entwicklungsharness liegt in `oracle/PdfOracle.java`; Eingabebytes, JAR, Harness und Compiler sind per SHA-256 belegt. UTF-8 verwendet wie der Original-Testloader Ersatzdecodierung. Reproduktion nach Repository-Einrichtung: `python3 reference/traderepublic-complete/oracle/run-oracle.py`. Der Lauf verwendet den Original-Fallback ohne erreichbaren CoinGecko-Katalog. Die Kryptoabrechnungen sind damit für den gedruckten Ticker verglichen; eine Kursquelle wird dadurch nicht konfiguriert.

`inventory.json` unterscheidet 188 finanzielle Matches, fünf sichtbare Original-Skips, 47 geschützte Originalfehler, vier Belegwidersprüche und vier erforderliche Stornozuordnungen. `baseline-support.json` hält die Regressionserwartung und die zuvor akzeptierten 119 Dateien fest. Der native Parser verwendet keine Dateinamen oder Fixturehashes.

Der Vergleich prüft alle 244 Buchungen einschließlich geordneter Units, Nullwerten, FX, Wertpapieridentität, Notizen und Ex-Datum. Die XML-Rundläufe prüfen außerdem Buchungszuordnungen und Gegenbuchungen. Drei spanische Altlayouts enthalten im Original ein abschließendes Leerzeichen im Wertpapiernamen, das beim XML-Einlesen ohnehin entfernt wird.

Kontoauszüge übernehmen belegte Geldbewegungen; enthaltene Wertpapierumsätze benötigen ihre Einzelabrechnung. Der englische Beleg `AccountStatementSummary01` bleibt vollständig gesperrt, weil der Original-Abgang der gedruckten Saldoerhöhung widerspricht. Bei geschützten Belegen entstehen keine Buchungen, Wertpapiere oder Skips. Belegweise Nachweise stehen in [native-traderepublic-complete.comparison.json](../native-traderepublic-complete.comparison.json).
