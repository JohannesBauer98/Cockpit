# Mehrere Vermögen als separate SQLite-Dateien

**Status:** Umgesetzt. Die Abnahmekriterien stehen unten.

## Ziel und Ausgangslage

Jedes Vermögen hat eine eigene SQLite-Datei. Beim Start wählst du aus, welches Vermögen du bearbeiten möchtest. Du kannst es schließen und ein anderes öffnen, ohne die App neu zu starten. Auch nach einem App-Update bleiben die Dateien an ihrem bisherigen Ort.

Vermögen unterstützt bereits das Anlegen und Öffnen separater SQLite-Dateien über **Ablage**. Die Standarddatei liegt schon außerhalb der App unter `~/Library/Application Support/Vermoegen/portfolio.sqlite`. Frühere App-Versionen öffneten die zuletzt genutzte Datei automatisch und legten bei Bedarf eine Standarddatei an. Die Startmaske macht die vorhandene Dateitrennung zum normalen Einstieg.

## Bedienung

- Beim normalen App-Start erscheint **Vermögen auswählen**. Die Maske zeigt zuletzt erfolgreich geöffnete Vermögen mit Namen und Speicherort. So lassen sich gleichnamige Dateien unterscheiden. Sie bietet **Datei öffnen …** und **Neues Vermögen …**. Das Öffnen einer SQLite-Datei über den Finder führt direkt zum gewählten Vermögen.
- Pro App-Sitzung ist jeweils ein Vermögen zur Bearbeitung geöffnet. Der Name ist im Arbeitsfenster sichtbar. **Ablage → Vermögen schließen** kehrt zur Auswahl zurück. Bereits gespeicherte Änderungen bleiben erhalten; offene Entwürfe, die beim Wechsel verloren gingen, werden vor dem Schließen bestätigt.
- Eine nicht mehr erreichbare Datei bleibt als solche erkennbar. Über **Datei neu auswählen …** kann ihr Eintrag nach einem erfolgreichen Öffnen aktualisiert werden. **Aus Liste entfernen** löscht nur den Eintrag. Fehler beim Öffnen lassen ein bereits geöffnetes Vermögen unverändert.
- Für neue Dateien schlägt die App `~/Library/Application Support/Vermoegen/Portfolios/` vor. Im Speicherdialog kannst du stattdessen einen eigenen beschreibbaren lokalen Ordner wählen. Die App arbeitet mit der ausgewählten Datei am gewählten Ort. Der Speicherort bleibt über **Einstellungen → Im Finder zeigen** erreichbar.
- Zum Teilen erstellst du über **Ablage → Datenbank sichern …** eine eigenständige SQLite-Kopie, die sich separat öffnen lässt. Änderungen an der Kopie werden unabhängig gespeichert. Gemeinsame Live-Bearbeitung und Synchronisierung einer aktiven Datenbank über Cloud- oder Netzlaufwerke sind nicht Teil dieser ersten Version.

## Umsetzung

1. **Dateiliste und Umstieg.** Einen kleinen lokalen Katalog mit Dateiverweis, letztem bekannten Namen und Öffnungszeit einführen. Er enthält keine Buchungen und ist für die Datenhaltung entbehrlich. Beim ersten Start nach dem Update den bisherigen `lastDatabasePath` und, sofern vorhanden, die bisherige Standarddatei als Kandidaten übernehmen. Beide bleiben an Ort und Stelle; derselbe Dateiverweis erscheint nur einmal. Ein nicht erreichbarer Altpfad bleibt auffindbar. Beim Start keine Datei öffnen, verschieben oder stillschweigend neu anlegen. Die vorhandene isolierte Testkonfiguration weiter unterstützen.
2. **Öffnen, Schließen und Wechseln.** In [AppModel.swift](../native/Sources/VermoegenApp/AppModel.swift) den Zustand „kein Vermögen geöffnet“ explizit modellieren. Eine ausgewählte Datei samt Inhalt, Revision und Verlauf vollständig laden und prüfen, bevor sie das aktuelle Vermögen ersetzt. Neue Dateien weiterhin exklusiv anlegen. Beim Schließen die SQLite-Verbindung freigeben, den Dokumentzustand zurücksetzen und die Dokumentidentität erneuern. Berichte, Kurs- und FX-Abrufe, Dividenden, Sparplanlauf und Importvorschauen an die aktive Identität und gegebenenfalls Revision binden, damit verspätete Ergebnisse von A nicht nach B gelangen. Der bisherige automatische Sparplanlauf beginnt erst nach dem ausdrücklichen Öffnen.
3. **Startmaske und Menü.** Die [Startmaske](../native/Sources/VermoegenApp/Views/PortfolioSelectionPage.swift) ersetzt die bisherige Wiederherstellungsansicht. [VermoegenApp.swift](../native/Sources/VermoegenApp/VermoegenApp.swift) und [RootView.swift](../native/Sources/VermoegenApp/Views/RootView.swift) verbinden Menü, Finder-Öffnen, Fenstertitel und Bestätigung offener Entwürfe. Festlegen und testen, dass das Schließen des Arbeitsfensters keine unsichtbare aktive Sitzung zurücklässt. Öffnen, Anlegen und Wiederfinden führen über dieselbe Validierung.
4. **Speicherorte und Weitergabe absichern.** In [PortfolioStore.swift](../native/Sources/PortfolioPersistence/PortfolioStore.swift) die vorhandenen Pfade für Öffnen, exklusive Neuanlage und konsistente Sicherung wiederverwenden. Der Zielordner muss auch SQLite-Begleitdateien erlauben. Fehler wie fehlende Schreibrechte oder eine inkompatible Datei konkret anzeigen. Andere Pfade zur bereits geöffneten Datei als dieselbe Datei erkennen. Das Backup als eigenständige Kopie prüfen; eine laufende SQLite-Datei kann noch Änderungen in ihrer WAL-Datei haben. Ein neues SQLite-Schema ist für den Katalog nicht vorgesehen.

## Abnahme

| Fall | Erwartetes Ergebnis |
| --- | --- |
| Erststart und normaler Neustart | Ohne Einträge sind Öffnen und Anlegen sichtbar; es entsteht keine leere Standarddatenbank. Nach einem Neustart erscheint die Auswahl mit den bisherigen Einträgen. |
| Umstieg und App-Update | Eine vorhandene Standarddatei und eine zuletzt genutzte Datei am eigenen Speicherort bleiben unverändert erreichbar. Ein alter fehlender Pfad kann neu zugeordnet werden. Austausch der `.app` lässt beide Dateien samt Änderungen bestehen. |
| Wechsel A → B → A | Zwei isolierte Datenbanken mit unterscheidbaren Buchungen anlegen. Änderungen, Verlauf und Undo/Redo bleiben je Datei getrennt. Offene Entwürfe werden vor dem Wechsel behandelt; verspätete Arbeit aus A wird nach dem Wechsel verworfen. |
| Fehler und Wiederfinden | Verschobene, nicht beschreibbare, fremde oder inkompatible Dateien erzeugen eine verständliche Meldung. Die App legt keinen Ersatz an und lässt eine aktive Sitzung intakt. Doppelte Verweise werden zusammengeführt; Entfernen aus der Liste löscht keine Datei. |
| Sicherung und Weitergabe | Bei geöffneter Datei eine Sicherung erstellen, nur die Sicherungsdatei in einen anderen Ordner kopieren, dort öffnen und bearbeiten. Sie enthält den zuletzt gespeicherten Stand; ihre Bearbeitung ändert das Original nicht. |

Für die Umsetzung zuerst gezielte Persistenz- und AppModel-Prüfungen ergänzen. Anschließend `python3 tools/prepare-example.py`, `python3 tools/check-native.py`, `python3 native/UITests/check.py`, `python3 tools/factory.py check` und `python3 tools/build-native.py` ausführen. Die sichtbare Bedienprobe verwendet `.local/fixtures/Vermoegen_Example.xml`, zwei getrennte Testdatenbanken unter `.local` und getrennte Sicherungs- und Exportpfade. Factory und Entwicklerdokumentation auf Basis der tatsächlich bestandenen Fälle aktualisieren.
