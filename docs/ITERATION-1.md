# Vermögen – Abschluss der ersten Testversion

Diese Entwicklungsrunde endet mit einer eigenständigen nativen Mac-App aus Swift/SwiftUI. Die Daten liegen lokal in SQLite; unverschlüsselte Portfolio-Performance-XML dient dem Austausch. Es wird kein Node-/React-Server benötigt. Die frühere verschlüsselte Datei bleibt ausgeschlossen.

Der Nutzer hat das Ziel ausdrücklich auf eine solide erste Testversion mit anschließendem Entwicklungsstopp und neuer Aufgabenverteilung begrenzt. Weitere Implementierungen starten erst nach einem neuen Auftrag. Vollständige 1:1-Parität mit Portfolio Performance wird nicht behauptet.

## Was du jetzt testen kannst

- Eigene Portfoliodatei anlegen/öffnen, PP-XML importieren/exportieren, sichern und Änderungen rückgängig machen.
- Wertpapiere, Konten und Depots verwalten; Buchungen und verknüpfte Konto-/Depotbewegungen erfassen.
- Bestände, Bewertung, Performance, Trades, Zahlungen, Allokation und Dashboards im dokumentierten Umfang ansehen.
- Geprüfte Trade-Republic-Belege als PDF vorprüfen und übernehmen; Stücke, Gebühren, Steuern, FX und Gegenbuchung einzeln kontrollieren; Dubletten vor der Übernahme erkennen.
- Buchungs-CSV einschließlich belegter Fremdwährungs- und Übertragsmodi sowie Wertpapierstammdaten-CSV mit eigener Vorschau importieren.
- Sparpläne anlegen und fällige Termine anhand des Wertpapierkalenders prüfen.

Der praktische Ablauf steht in `TESTVERSION.md`. Für den ersten Test ist eine separate native Datei vorgesehen; deine ursprüngliche XML bleibt unverändert.

## Was in dieser Runde verbessert wurde

Sieben englische Trade-Republic-Dividendenfälle hatten fehlende US-Quellensteuer. Der Parser übernimmt jetzt die belegten Steuer- und FX-Units und erhält Originalnotizen, Ex-Datum und Reihenfolge. Vier belastete Vorabpauschalen sind ergänzt; ein Fehler verwirft die vollständige Dateivorschau.

Wertpapierstammdaten-CSV legt neue Titel an und ermöglicht begrenzte Änderungen von Notizen, historischen Kursen sowie Datum-/Kurslimitattributen. Der Import prüft unbekannte oder veraltete Spaltenzuordnungen und XML-Verlustfreiheit vor einem atomaren SQLite-Schritt.

Bearbeitungsdialoge dürfen inzwischen geänderte oder gelöschte Daten nicht mit alten Entwürfen überschreiben. Dateiersatz und Wiederherstellung sind ebenfalls an den ursprünglichen Projektstand gebunden. Ein leeres Portfolio bietet direkte Einstiegsaktionen. Die PDF-Vorschau zeigt die tatsächlichen Einzelwerte einer Buchung.

Sparplanvorschau und Ausführung verwenden denselben Wertpapierkalender. Der belegte NYSE-Feiertagsfall vom 4. Juli wird am 7. Juli vorgeschlagen; Änderungen am Plan oder Wertpapier machen die alte Vorschau ungültig.

## Prüfergebnis und Aussagegrenzen

Der vollständige Release bestand **5.637 native Prüfungen**, jeweils in Debug und optimiertem Release, sowie **1.509 Ansichts-/Anwendungsprüfungen** und **19 Factorytests**. Diese Prüfzahlen sind kein Prozentmaß der Produktvollständigkeit. App-Build, lokale Signatur und Quell-/Binärprüfsummen sind aufgezeichnet.

Der Bankkorpus umfasst 960 öffentliche Originalbelege: 672 finanzielle Matches, sechs separat geprüfte reine Skip-Belege und 282 abgewiesene Varianten. Bei akzeptierten Fällen gab es keine Abweichungen und keine Regression. Die ursprüngliche private Beispiel-XML ist unverändert; 71 private Originalvergleiche gehören zum Release.

Die sichtbare Prüfung des vorherigen Builds bestätigte App-Start, Übersicht und das Anlegen einer separaten leeren Datei. Die danach ergänzten Dialoge und Funktionen sind automatisiert geprüft; eine vollständige interaktive Abnahme aller neuen Abläufe steht noch aus. PP-ID-Anmeldung und authentifizierte Keychain-Abläufe sind nicht vollständig praktisch abgenommen.

## Noch offen: tatsächliche Funktionen und bekannte Fehler

| Priorität | Bereich | Aktuelle Grenze / nächster sinnvoller Auftrag |
|---|---|---|
| Zuerst testen | Eigene Trade-Republic-PDFs | 119 von 248 öffentlichen Varianten sind genau originalverglichen. 70 gewöhnliche Original-Layouts fehlen noch, darunter Kontoauszüge, Krypto, internationale Handels- und ausgewählte Zahlungs-/Kapitalmaßnahmenbelege. Danach gezielt die tatsächlich benötigten Dokumente ergänzen. |
| Zuerst testen | Native Bedienung | Ganze Alltagsabläufe mit eigenen Testdaten durchspielen: Anlage, Import, Dublette, Bearbeiten, Undo/Redo, Sicherung, Wiederöffnen. Tabellenbreiten, Tastatur, Auswahl und Fehlermeldungen praktisch bewerten. |
| Konkreter Fehler | Gleich codiertes Konto und Depot | Journalfilter und Detailnavigation unterscheiden teilweise nur die ID. Wenn Konto und Depot dieselbe ID besitzen, können Zeilen gemischt oder falsche Details geöffnet werden. Eigentümer als Kombination aus Typ und ID führen; gleichnamige Ziele eindeutig beschriften. |
| Nach Bedarf | Bereits gespeicherte TR-Buchungen | Parserkorrekturen reparieren vorhandene Buchungen nicht automatisch. Ein erneuter Import unterliegt der Dublettenprüfung. Eine gezielte Vergleichs-/Korrekturansicht wäre ein eigener Auftrag; keine doppelte Übernahme als automatische Reparatur. |
| Nach Bedarf | CSV-Bestandslisten | Ein geprüfter Entwicklungsentwurf liegt im Arbeitsbereich, ist aber nicht in der App integriert. Er erzeugt Käufe samt Kontobelastung; dieser Vertrag muss vor Freigabe verständlich in Vorschau und Übernahme eingebaut werden. |
| Nach Bedarf | Fortgeschrittene Buchungs-/Transferfälle | Komplexe Short-Überträge, gemischte Long-/Short-Phasen, weitere Filter-/Gewichtungsfälle und allgemeine tagesgleiche Losreihenfolgen sind nicht vollständig originalbelegt. |
| Nach Bedarf | Kapitalmaßnahmen | Splits und ausgewählte Ereignisse sind implementiert; vollständige Spin-off-/Merger-/Storno-/sonstige Corporate-Action-Parität fehlt. |
| Nach Bedarf | Dashboards und Berichte | Alle 63 erfassten Widgetkennungen haben Renderpfade. Frei konfigurierte Datenreihen, Vorsteuer-/Klassifikationsvarianten und komplexe Filter sind trotzdem nur teilweise unterstützt; keine vollständige PP-Diagrammparität. |
| Nach Bedarf | XML-Sonderfälle | Erhalt vieler unbekannter Metadaten ist geprüft. Nicht sicher exportierbare Alias-/Kommentar-/Konfigurationsänderungen werden geschützt abgewiesen. Allgemeine Parität aller PP-Dateivarianten ist offen. |
| Nach Bedarf | Weitere Sparplanvarianten | Kalender und belegte Termine sind geprüft. Sämtliche Kosten-, Frequenz- und Sonderkonfigurationen sind damit nicht vollständig abgedeckt. |

Die 129 abgewiesenen Trade-Republic-Belege sind getrennt eingeordnet: **70 fehlende gewöhnliche Layouts**, **47 Originalfehler**, **drei Original-/Belegwidersprüche**, **vier Fälle mit notwendiger Originalzuordnung** und **fünf noch nicht abgebildete Original-Skips**. Originalfehler und widersprüchliche Belege sind keine normalen noch zu portierenden Erfolge.

## Noch ungeprüft oder nur teilweise belegt

- Echter interaktiver PP-ID-Login, authentifizierte Kursabrufe und vollständiger Keychain-Ablauf.
- Persönliche API-Schlüssel und sämtliche Varianten kostenpflichtiger Kurs-/Suchanbieter. Vorhandene Offline-/öffentliche Referenzen ersetzen diese Live-Tests nicht.
- Vollständige sichtbare Bedienabnahme, insbesondere mehrere Fenster, Tastatur-/Fokusverhalten und alle importierten Dashboard-Konfigurationen.
- Remote-Ausführung der konfigurierten CI. Lokale vollständige Prüfungen wurden ausgeführt.

Ein SQLite-Backup bildet den konsistenten Datenbankstand zum Kopierzeitpunkt ab; vollständig gespeicherte Änderungen einer anderen Verbindung können enthalten sein. Es ist kein eingefrorener Screenshot des vorherigen Fensters.

## Absichtlich zurückgestellt

Weitere Bankports haben derzeit keine Priorität. DAB, Onvista und DEGIRO bleiben als getrennte Entwicklungsstände unter `work/` erhalten und sind **nicht Bestandteil dieser Testversion**. Der DAB-Integrationsversuch erkannte einen Consorsbeleg fälschlich; der Router wurde vollständig aus der App zurückgenommen. Der Stand benötigt vor einer späteren Übernahme insbesondere bankübergreifende Erkennungstests. Onvista besitzt isolierte Vergleiche; DEGIRO bleibt ein noch nicht vollständig integrierter Zwischenstand.

Bereits früher integrierte weitere Banken bleiben in ihrem dokumentierten Teilumfang vorhanden. Daraus folgt keine vollständige Unterstützung aller ihrer Belege. Das größere Bankinventar der Factory bleibt erhalten.

## Vorschlag für die nächste Aufgabenverteilung

Die nächste Runde sollte sich an deinem Testbefund orientieren. Diese Pakete lassen sich überwiegend unabhängig vergeben:

1. **Trade-Republic-Agent:** deine noch abgewiesenen tatsächlich benötigten Dokumenttypen ergänzen; Originalwerte, Steuer/FX, Metadaten, XML und Fehleratomarität vergleichen.
2. **Bedienungs-Agent:** gemeldete Alltagsprobleme und den konkreten Journalfilter-/Zieltypenfehler beheben; bestehende Import-/Editor-Sicherungen erhalten.
3. **Import-Agent:** den vorhandenen Bestandslisten-CSV-Entwurf mit Vorschau, ausdrücklicher Kontobelastung, Revision, XML und einem Undo-Schritt integrieren.
4. **Datenanbieter-Agent:** PP-ID/Keychain und die von dir tatsächlich verwendeten Kursanbieter praktisch abnehmen; unbestätigte Live-Pfade gezielt korrigieren.
5. **Fachlogik-Agent:** einen benötigten offenen Buchungs-, Kapitalmaßnahmen- oder Dashboardfall nach dem anderen mit unabhängigen Originalwerten schließen.

Gemeinsame Dateien, Datenmodell und endgültigen Release sollte jeweils ein Integrationsverantwortlicher koordinieren. Weitere Implementierungen wurden für diese Runde beendet; es gibt keine zugesagte Endzeit für sämtliche verbleibende PP-Funktionen.

## Nachweise im Quellcodepaket

- `reference/native-checkpoint.json`: vollständiger ausgeführter Release und Prüfsummen.
- `reference/native-traderepublic-complete.comparison.json` und `reference/traderepublic-complete/inventory.json`: alle 248 Fälle und Gründe.
- `reference/native-security-csv.comparison.json`, `native-plan-preview.comparison.json`, `native-testable-workflows.comparison.json`: neue begrenzte Funktionen.
- `docs/IMPORT_GAPS.md`, `docs/VERIFICATION.md`, `factory/features.json`, `factory/tasks.json`: detailliertes Inventar und Prüfvertrag.
