# Selbst an Vermögen weiterarbeiten

Das Projekt ist ein Swift-Package mit einer nativen SwiftUI-App. Für Änderungen an der Anwendung brauchst du Swift; Node, React und TypeScript sind keine Laufzeitabhängigkeiten. Python steuert Build und Prüfungen. Java wird ausschließlich für unabhängige Vergleiche mit dem Original verwendet.

## Einstieg auf diesem Mac

Öffne den Repository-Ordner in deinem Editor. `native/Package.swift` beschreibt die Module. Mit einer vollständigen Xcode-Installation kannst du dieses Package auch direkt öffnen; die mitgelieferten Skripte funktionieren mit den hier installierten Command Line Tools.

```sh
python3 tools/prepare-example.py
python3 tools/build-native.py --debug
testdaten="$(mktemp -d "$PWD/.local/bedienprobe.XXXXXX")"
open -n --env VERMOEGEN_DATA_DIR="$testdaten" "$PWD/dist/Vermoegen.app"
```

`prepare-example.py` kopiert `Vermoegen_Example.xml` aus Downloads nach `.local/fixtures/Vermoegen_Example.xml`. Bei einer Bedienprobe importierst du diese Datei über **Ablage → PP-XML importieren …** in die eigene Testdatenbank. Prüfe unter **Einstellungen → Im Finder zeigen**, dass die geöffnete Datenbank im neuen Testordner liegt. Danach prüfst du den geänderten Ablauf mit den Beispieldaten. Änderungen speichert die App in SQLite. Für Exporte verwendest du eine neue Datei im Testordner.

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

Der Augen-Button neben dem Filter schaltet den Datenschutzmodus für alle Fenster um. Die Einstellung bleibt beim nächsten Start erhalten. Maskiere Finanzwerte in neuen Ansichten mit `FinancialValue` und verwende `FinancialContent` für Diagramme und andere Darstellungen, deren Form, Farbe oder Reihenfolge die Werte verrät. Vorschauen mit Finanzwerten lassen sich im Datenschutzmodus weiterhin schließen; der gemeinsame Editor unterbindet das Speichern aus einem ausgeblendeten Formular. Namen, Datumsangaben, Währungen und Filter bleiben sichtbar. Exporte enthalten weiterhin die Originalwerte.

## Eine fachliche Funktion erweitern

1. Lies den zugehörigen Eintrag in `factory/features.json` und die Aufgabe in `factory/tasks.json`. Dort stehen nachgewiesener Umfang und offene Grenzen.
2. Suche den Originalfall in der gepinnten PP-Quelle und die vorhandenen Referenzen unter `reference`. Für neue Rechen- oder Importregeln benötigst du unabhängige Originalwerte, nicht nur Erwartungen aus dem neuen Swift-Code.
3. Implementiere die Regel im zuständigen Modul. Halte den Fehlerfall sichtbar: unbekannte Belegvarianten, fehlende Wechselkurse oder nicht darstellbare XML-Änderungen dürfen keine erfundenen Werte ergeben.
4. Verbinde die Funktion mit der bestehenden Vorschau-/Speicherlogik. Asynchrone Ergebnisse müssen Projektidentität und Revision beachten. Materialisierte Berichtsobjekte sind reine Berechnungsdaten und dürfen nicht gespeichert werden.
5. Führe die zur Änderung passenden Prüfungen aus. Aktualisiere die Factory und ihren konkreten Nachweis, ohne einen begrenzten Vergleich als vollständige Funktionsparität zu kennzeichnen.

```sh
python3 tools/check-native.py
# Für einen gezielten Lauf die passenden Module angeben.
PP_CHECK_MODULES=io,persistence python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
```

Die IO- und SQLite-Checks laden standardmäßig das lokale Vermögen-Beispiel. Fehlt die Datei, bricht der betroffene Prüflauf mit einem Hinweis auf `prepare-example.py` ab. Die GitHub-Prüfungen setzen `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml` für ihren öffentlichen Testlauf. Ein Modulcheck prüft nur seinen Bereich. Bei Finanzlogik zählen unabhängige Beträge, Daten, Währungen und Geschäftsregeln. Prüfe Fenster, Dialoge und Tastaturbedienung zusätzlich in der laufenden App.

## Mit mehreren Agenten arbeiten

`AGENTS.md` legt die Modulzuständigkeiten fest. Gib jedem Auftrag einen klaren Dateibereich, den fachlichen Vertrag und einen prüfbaren Abschluss. Prüfe vor Änderungen den gemeinsamen Arbeitsstand mit `git status --short` und vereinbare gemeinsame Datentypen vor parallelen Änderungen. Melde bei der Übergabe geänderte Dateien, die ausgeführten Befehle mit Ergebnis und noch offene Befunde. Der Integrationsagent führt den abschließenden Build und die Bedienprobe durch. Während eines Release-Laufs bleiben Quellcode und Prüfeingaben unverändert. Analysen können unter `work/` weiterlaufen.

Neue private Dateien gehören nach `.local`, temporäre Arbeiten nach `work`. Beide Verzeichnisse bleiben aus dem Quellarchiv ausgeschlossen. API-Schlüssel gehören in den macOS-Schlüsselbund. Der REA-Workflow ist in `REA.md` beschrieben und bleibt ein Entwicklungswerkzeug.

## Einen nachvollziehbaren Stand ausliefern

```sh
python3 tools/release-native.py
```

Der Release prüft das Vermögen-Beispiel und die öffentlichen Referenzen in Debug und Release, die Ansichtslogik, die Factory, den App-Build und dessen Signatur. Für einen Release-Prüflauf mit dem öffentlichen Beispiel setze `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml`. Weitere private Prüfdateien werden bei Bedarf über die dokumentierten `PP_*`-Variablen mit `--with-optional-checks` eingebunden. Die tatsächlichen Ergebnisse einschließlich der Prüfsumme der Beispiel-XML stehen anschließend in `reference/native-checkpoint.json`.

Committe den geprüften Stand lokal. `python3 tools/package-native.py <neuer-Ausgabeordner>` erzeugt App und Quellarchive aus genau diesem Stand und überprüft die Hashes. Das Paket enthält keine private Datenbank. Es wird dabei nichts hochgeladen oder veröffentlicht.

Weitere Details stehen in `ARCHITECTURE.md`, `VERIFICATION.md` und `IMPORT_GAPS.md`.
