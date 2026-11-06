# Nativer Umsetzungsplan

Ziel ist ausschließlich die native Swift-/SwiftUI-macOS-App. SQLite ist autoritativ, PP 0.90.0 XML das Austauschformat. Die ehemalige verschlüsselte Datei ist ausgeschlossen. Der aufgegebene Webprototyp bleibt als ignorierte Entwicklungsreferenz archiviert.

Die Referenz ist Portfolio Performance **0.90.0**, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`; native Ports orientieren sich am separaten Tag-Archiv `work/pp-0.90.0`. REA dokumentiert Artefakt- und Source-Provenienz, während das Original-JAR die unabhängigen Ergebniswerte liefert.

## Abfolge

1. Geprüfte native Modul-/SQLite-/SwiftUI-Basis erhalten; sichtbare Bedienabnahme getrennt abschließen.
2. XML-Import und strukturellen Export mit Metadaten und Gegenbuchungen unabhängig prüfen.
3. Native Fachberechnungen gegen Originalwerte verifizieren: Kontostände, Bestände, FX, FIFO, IRR, TWR, Risiko und Wertpapierperformance.
4. CSV-, IB-Flex- und PDF-Importvorschauen vollständig nativ anbinden. Bankvarianten einzeln gegen öffentliche PP-Fixtures prüfen; unbekannte Varianten zurückweisen.
5. Sparpläne, Ereignisse, Klassifikationen, Watchlists, Dashboards und Online-Daten jeweils mit echter Speicherung und dokumentierten Grenzen ergänzen.
6. Relevante Prüfungen, nativen Produktionsbuild und sichtbare App-Kontrolle abschließen.

## Factory

`factory/features.json` und `factory/tasks.json` enthalten das versionsgebundene Inventar und die Abhängigkeiten. Es gibt 173 erfasste Funktionsbereiche einschließlich aller 142 registrierten PDF-Adapter. Das ist ein Arbeitsinventar, kein Vollständigkeits- oder Paritätsgrad. Die Python-CLI `tools/factory.py` ist ohne Node bedienbar.

Die Funktionsstatuswerte `planned`, `partial`, `implemented` und `verified` dürfen nur im angegebenen Geltungsbereich gelesen werden. Historische Web-Prüfungen sind Referenzmaterial und werden nicht automatisch zu nativen Nachweisen. Eine implementierte Parserregel bedeutet keine Unterstützung aller Dokumentvarianten einer Bank. `verified` benötigt tatsächlich ausgeführte, passende Originalvergleiche.

Aufgaben verwenden `planned`, `active` und `done` sowie einen ausdrücklich begrenzten `scope`. `done` verlangt erledigte Abhängigkeiten und mindestens einen bestandenen öffentlichen Vergleich oder nativen Release-Checkpoint unter `reference/`; eine Originalwertdatei ohne nativen Vergleich reicht nicht. Erledigte Basisaufgaben bedeuten keine vollständige zugehörige Feature-Parität. Breite Erweiterungen für Kontotypen, Transfers, Berichte, Anbieter und Bedienabnahme bleiben eigene offene Aufgaben.

Die nächste Importpriorität sind einzeln originalbelegte Flatex-Fremdwährungsdividenden und ein FX-Einzelverkauf. Die zuvor priorisierten S-Broker-FX-/Altdividendenlayouts sowie Comdirect-Fondsrabatte und Fremdwährungssteuerfälle sind im jeweils dokumentierten Umfang umgesetzt. Stornos, widersprüchliche Originalbeträge und fehlende Bankkennungen benötigen gesonderte Zuordnungs-/Grenzaufgaben. Der große Korpus dient als Regression, nicht als Prozentmaß der gesamten Bankfunktion.

## Abnahme

Prüfungen sollen Geschäftsinvarianten und unabhängig aufgezeichnete PP-Werte abdecken. Native XML-Dateien werden zusätzlich vom Original-JAR geladen. Die SQLite-Persistenz wird über Schließen/Wiederöffnen geprüft. Nicht implementierte Funktionen bleiben in Oberfläche und Factory ausdrücklich erkennbar.
