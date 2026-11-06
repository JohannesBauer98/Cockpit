# Trade Republic: vollständiges öffentliches Originalinventar

Alle 248 Textfixtures in `fixtures/` sind unveränderte Bytekopien aus Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, Pfad `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/traderepublic/`.

Originalprojekt: https://github.com/portfolio-performance/portfolio . Copyright der ursprünglichen Autoren; EPL-1.0, siehe `LICENSE`. Keine privaten Nutzerbelege enthalten. Native Regeln leiten sich aus `TradeRepublicPDFExtractor.java` derselben Version ab.

`original.pp-0.90.0.json` enthält die tatsächliche Ausführung aller 248 Originalfälle mit unverändertem installiertem JAR. Der verwendete reine Entwicklungsharness liegt in `oracle/PdfOracle.java`; Eingabebytes, JAR, Harness und Compiler sind SHA256-belegt. UTF-8 verwendet wie der Original-Testloader Ersatzdecodierung. Reproduktion nach Repository-Einrichtung: `python3 tools/oracle/run-pdf.py traderepublic reference/traderepublic-complete/fixtures/*.txt`.

`inventory.json` unterscheidet genau verglichene finanzielle Dokumente, echte noch fehlende Layouts, Originalfehler, Belegwidersprüche, erforderliche Stornozuordnung und Original-Skips. `baseline-support.json` ist die explizite Regressionserwartung; es ist keine Laufzeit-Erkennungstabelle. Der native Parser verwendet keine Dateinamen oder Fixturehashes.

Die ursprünglichen 87 deutschen Kauf-/Verkauf-/Sparplan-/Dividendenbelege waren eine Teilmenge. Der neue Vergleich behält alle 248 Fälle im Nenner und prüft zusätzlich die vollständige geordnete Unit-Struktur einschließlich Nullwerten, Originalnamen/-notizen und Ex-Daten. Die App übernimmt nur fehlerfreie Vorschauen; nicht unterstützte Dokumente werden nicht teilweise übernommen.
