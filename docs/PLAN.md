# Nativer Umsetzungsplan

Ziel ist ausschließlich die native Swift-/SwiftUI-macOS-App. SQLite ist autoritativ, PP 0.90.0 XML das Austauschformat. Die ehemalige verschlüsselte Datei ist ausgeschlossen. Der aufgegebene Webprototyp bleibt als ignorierte Entwicklungsreferenz archiviert.

Die Referenz ist Portfolio Performance **0.90.0**, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`; native Ports orientieren sich am separaten Tag-Archiv `work/pp-0.90.0`. REA dokumentiert Artefakt- und Source-Provenienz, während das Original-JAR die unabhängigen Ergebniswerte liefert.

## Abfolge

1. Native Module, SQLite und deutsche SwiftUI-Arbeitsoberfläche fertigstellen.
2. XML-Import und strukturellen Export mit Metadaten und Gegenbuchungen unabhängig prüfen.
3. Native Fachberechnungen gegen Originalwerte verifizieren: Kontostände, Bestände, FX, FIFO, IRR, TWR, Risiko und Wertpapierperformance.
4. CSV-, IB-Flex- und PDF-Importvorschauen vollständig nativ anbinden. Bankvarianten einzeln gegen öffentliche PP-Fixtures prüfen; unbekannte Varianten zurückweisen.
5. Sparpläne, Ereignisse, Klassifikationen, Watchlists, Dashboards und Online-Daten jeweils mit echter Speicherung und dokumentierten Grenzen ergänzen.
6. Relevante Prüfungen, nativen Produktionsbuild und sichtbare App-Kontrolle abschließen.

## Factory

`factory/features.json` und `factory/tasks.json` enthalten das versionsgebundene Inventar und die Abhängigkeiten. Es gibt 172 anfängliche Funktionsbereiche einschließlich aller 142 registrierten PDF-Adapter. Das ist ein Arbeitsinventar, kein Vollständigkeits- oder Paritätsgrad. Die Python-CLI `tools/factory.py` ist ohne Node bedienbar.

Die Statuswerte `planned`, `partial`, `implemented` und `verified` dürfen nur im angegebenen Geltungsbereich gelesen werden. Historische Web-Prüfungen sind Referenzmaterial und werden nicht automatisch zu nativen Nachweisen. Eine implementierte Parserregel bedeutet keine Unterstützung aller Dokumentvarianten einer Bank. `verified` benötigt tatsächlich ausgeführte, passende Originalvergleiche.

## Abnahme

Prüfungen sollen Geschäftsinvarianten und unabhängig aufgezeichnete PP-Werte abdecken. Native XML-Dateien werden zusätzlich vom Original-JAR geladen. Die SQLite-Persistenz wird über Schließen/Wiederöffnen geprüft. Nicht implementierte Funktionen bleiben in Oberfläche und Factory ausdrücklich erkennbar.
