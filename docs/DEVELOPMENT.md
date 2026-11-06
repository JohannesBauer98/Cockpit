# Selbst an Vermögen weiterarbeiten

Das Projekt ist ein Swift-Package mit einer nativen SwiftUI-App. Für Änderungen an der Anwendung brauchst du Swift; Node, React und TypeScript sind keine Laufzeitabhängigkeiten. Python steuert Build und Prüfungen. Java wird ausschließlich für unabhängige Vergleiche mit dem Original verwendet.

## Einstieg auf diesem Mac

Öffne den Repository-Ordner in deinem Editor. `native/Package.swift` beschreibt die Module. Mit einer vollständigen Xcode-Installation kannst du dieses Package auch direkt öffnen; die mitgelieferten Skripte funktionieren mit den hier installierten Command Line Tools.

```sh
python3 tools/build-native.py --debug --data-directory .local/meine-entwicklung
open dist/Vermoegen.app
```

Der gesonderte Datenordner hält Entwicklungsversuche von der normalen App-Datenbank getrennt. Importiere dort bei Bedarf eine Kopie deiner unverschlüsselten PP-XML-Datei. XML-Import liest die Quelle; gespeichert wird in SQLite. Öffne die reguläre Datenbank nur, wenn du tatsächlich mit deinem laufenden Datenbestand arbeiten möchtest.

## Wo eine Änderung hingehört

| Änderung | Einstieg |
|---|---|
| Farben, Abstände, gemeinsame Darstellung | `native/Sources/VermoegenApp/Views/Design.swift` |
| Navigation und Seiten | `native/Sources/VermoegenApp/Views/RootView.swift` und die jeweilige Page |
| Anwendungszustand, Projektwechsel, Speichern | `native/Sources/VermoegenApp/AppModel.swift` |
| Bewertung, Renditen, Einstand, Berichtsfilter | `native/Sources/PortfolioCore` |
| XML, CSV, Bankbelege | `native/Sources/PortfolioIO` |
| Kurse, Suchanbieter, Dividendenfeeds | `native/Sources/PortfolioMarketData` |
| SQLite, Sicherung, atomare Änderungen, Undo | `native/Sources/PortfolioPersistence` |

SwiftUI beschreibt die Oberfläche aus ihrem Zustand. Die Views erzeugen zunächst Entwürfe; die bestehende Speicherlogik prüft und übernimmt Änderungen. Finanzberechnungen bleiben außerhalb der Views. Geld, Anteile und Kurse bleiben Dezimalstrings beziehungsweise skalierte Ganzzahlen. Verwende für eine neue Geldberechnung die vorhandenen Decimal-Hilfen statt `Double`.

## Eine fachliche Funktion erweitern

1. Lies den zugehörigen Eintrag in `factory/features.json` und die Aufgabe in `factory/tasks.json`. Dort stehen nachgewiesener Umfang und offene Grenzen.
2. Suche den Originalfall in der gepinnten PP-Quelle und die vorhandenen Referenzen unter `reference`. Für neue Rechen- oder Importregeln benötigst du unabhängige Originalwerte, nicht nur Erwartungen aus dem neuen Swift-Code.
3. Implementiere die Regel im zuständigen Modul. Halte den Fehlerfall sichtbar: unbekannte Belegvarianten, fehlende Wechselkurse oder nicht darstellbare XML-Änderungen dürfen keine erfundenen Werte ergeben.
4. Verbinde die Funktion mit der bestehenden Vorschau-/Speicherlogik. Asynchrone Ergebnisse müssen Projektidentität und Revision beachten. Materialisierte Berichtsobjekte sind reine Berechnungsdaten und dürfen nicht gespeichert werden.
5. Führe die zur Änderung passenden Prüfungen aus. Aktualisiere die Factory und ihren konkreten Nachweis, ohne einen begrenzten Vergleich als vollständige Funktionsparität zu kennzeichnen.

```sh
PP_CHECK_MODULES=core python3 tools/check-native.py
PP_CHECK_MODULES=io python3 tools/check-native.py
PP_CHECK_MODULES=market python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
```

Ein Modulcheck prüft nur seinen Bereich. Reine Text-/Layoutänderungen brauchen keine Tests, die lediglich denselben Text wiederholen. Bei Finanzlogik zählen unabhängige Beträge, Daten, Währungen und Geschäftsregeln. Die Headless-Ansichtsprüfungen ersetzen keine sichtbare Prüfung der Fenster, Dialoge und Tastaturbedienung.

## Mit mehreren Agenten arbeiten

`AGENTS.md` legt Modulzuständigkeiten fest. Gib jedem Auftrag einen klaren Dateibereich, den fachlichen Vertrag und einen prüfbaren Abschluss. Vereinbare gemeinsame Datentypen vor parallelen Änderungen. Änderungen verschiedener Agenten sind im gemeinsamen Checkout sofort sichtbar. Während eines Release-Laufs bleiben Quellcode und Prüfeingaben unverändert; Analysen können unter `work/` weiterlaufen.

Neue private Dateien gehören nach `.local`, temporäre Arbeiten nach `work`. Beide Verzeichnisse bleiben aus dem Quellarchiv ausgeschlossen. API-Schlüssel gehören in den macOS-Schlüsselbund. Der REA-Workflow ist in `REA.md` beschrieben und bleibt ein Entwicklungswerkzeug.

## Einen nachvollziehbaren Stand ausliefern

```sh
python3 tools/release-native.py
```

Der Release prüft die öffentlichen Referenzen in Debug und Release, die Ansichtslogik, die Factory, den App-Build und dessen Signatur. Private Prüfdateien sind optional und müssen ausdrücklich über die dokumentierten `PP_*`-Variablen mit `--with-optional-checks` eingebunden werden. Die tatsächlichen Ergebnisse stehen anschließend in `reference/native-checkpoint.json`.

Committe den geprüften Stand lokal. `python3 tools/package-native.py <neuer-Ausgabeordner>` erzeugt App und Quellarchive aus genau diesem Stand und überprüft die Hashes. Das Paket enthält keine private Datenbank. Es wird dabei nichts hochgeladen oder veröffentlicht.

Weitere Details stehen in `ARCHITECTURE.md`, `VERIFICATION.md` und `IMPORT_GAPS.md`.
