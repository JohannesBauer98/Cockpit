# Native Architektur

Die primäre Anwendung ist eine **native macOS-App in Swift und SwiftUI**. Sie verwendet weder Browser noch WebView, Electron, Node-Server oder Node-Laufzeit. Der frühere Webprototyp ist ausschließlich als ignorierte Entwicklungsreferenz unter `work/web-prototype` archiviert.

## Module

- `native/Sources/PortfolioCore`: Codable-/Sendable-Modelle, exakte Decimal-Rechnung, Kontostände, Bestände, FIFO, FX, Renditen, Risiko, Sparpläne und Wertpapierauswertungen.
- `native/Sources/PortfolioIO`: PP-XML-Import/Export mit eigenem Referenzgraphen sowie native Importvorschauen. Foundation verarbeitet XML; der Export bewahrt unbekannte Metadaten und weist nicht verlustfrei darstellbare Änderungen zurück.
- `native/Sources/PortfolioPersistence`: autoritative lokale SQLite-Datenbank, atomare Änderungen, Historie und Sicherung.
- `native/Sources/VermoegenApp`: deutsche SwiftUI-Oberfläche.
- `native/Checks`: ausführbare Prüfungen, da die installierten Command Line Tools keine XCTest-Laufzeit enthalten.
- `factory` und `tools/factory.py`: Funktionsinventar und Abhängigkeitsplanung; keine vollständige Paritätsbehauptung.
- `reference` und `tools/oracle`: unabhängige Original-PP-Werte und Testadapter. Java und Python werden nur von den Oracle-Entwicklungswerkzeugen verwendet, niemals von der nativen App.

## Daten und XML

Finanzwerte werden als Dezimalstrings gespeichert und mit Foundation `Decimal` berechnet. PP-Geldwerte haben Faktor 10², Stückzahlen und Kurse Faktor 10⁸. Binäre Fließkommazahlen sind ausschließlich für abgeleitete Renditen und Diagramme zulässig.

SQLite bleibt autoritativ; XML ist das Austauschformat. Der native Import unterstützt Formatversion 70 aus PP 0.90.0. Relative und ID-basierte Referenzen werden auf Objekte aufgelöst. Beim Export werden Definitionen in Lesereihenfolge ausgegeben und Referenzen neu berechnet. Neue Käufe/Verkäufe erzeugen Konto-/Depotpaare; auf der Kontoseite sind Stückzahl und Einheiten null beziehungsweise leer.

Unbekannte XML-Felder bleiben erhalten. Kommentare und gemischter XML-Inhalt werden bei Änderungen ausdrücklich abgewiesen, wenn kein verlustfreier Export gewährleistet ist. Unverändertes XML wird bytegleich zurückgegeben. Ein erneuter nativer Import prüft die modellierten Inhalte vor Ausgabe des Exports.

Private Daten und Datenbanken bleiben unter `.local`; Scratch-Dateien unter `work`. Die frühere verschlüsselte Datei und ihr iCloud-Pfad werden weder gelesen noch benötigt. Referenzen im Repository sind eigens erstellte synthetische Daten oder ausdrücklich gekennzeichnete öffentliche PP-Test-Fixtures.
