# Portfolio Workbench

Vermögen ist eine eigenständige macOS-App in Swift und SwiftUI. SQLite ist die maßgebliche Datenquelle. Portfolio Performance 0.90.0 XML dient zum Import und Export. Die frühere verschlüsselte Portfoliodatei und der iCloud-Pfad sind vom Projekt ausgeschlossen.

## Zuständigkeiten

| Rolle | Zuständig für |
| --- | --- |
| Integration | `native/Package.swift`, `PortfolioPersistence`, `PortfolioMarketData`, `AppModel.swift`, App-Einstieg, Build-Werkzeuge und Zusammenführung |
| Domäne | `native/Sources/PortfolioCore`, zugehörige Tests sowie `native/Checks/CoreChecks.swift` und `native/Checks/PrivateCoreChecks.swift` |
| Oberfläche | `native/Sources/VermoegenApp/Views` |
| Verifikation | `native/Sources/PortfolioIO`, zugehörige Checks, `factory`, `docs`, `reference` und `tools/oracle` |

Der Nutzer hat eigenständige Umsetzung, lokale Computerbedienung, das Starten von Portfolio Performance und parallele Agentenarbeit im verfügbaren Umfang freigegeben. Führe freigegebene Routinearbeit selbstständig aus. Arbeite bei unabhängigen Aufgaben parallel. Prüfe zu Beginn `git status --short`, verteile Dateibereiche und stimme Änderungen an gemeinsamen Schnittstellen vorab ab. Respektiere vorhandene Änderungen im gemeinsamen Checkout. Jede Übergabe nennt geänderte Dateien, ausgeführte Prüfungen und offene Befunde.

## Arbeitsablauf

1. Ordne die Aufgabe dem Modul und den vorhandenen Prüfungen zu. Die Einstiegspunkte stehen in [Entwicklung](docs/DEVELOPMENT.md). Für den nachgewiesenen Funktionsumfang und offene Fälle prüfe `factory/features.json` und `factory/tasks.json`.
2. Prüfe vor einer fachlichen Änderung die gepinnte Quelle `work/pp-0.90.0` (Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`) und verwende das installierte PP-0.90.0-JAR für unabhängige Referenzwerte.
3. Führe die passenden nativen Checks aus und schließe die Integration mit einem tatsächlichen App-Build und einer sichtbaren Bedienprobe ab. Halte den geprüften Umfang und offene Funktionen konkret fest. Vollständige Parität setzt dokumentierte Vergleiche voraus.

Die Befehle starten im Repository-Stamm.

```sh
python3 tools/prepare-example.py
python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
python3 tools/build-native.py
```

`native/Checks` enthält die ausführbare Testsuite für das lokale macOS-26.5-SDK. Die installierten Command Line Tools liefern weder XCTest noch das neuere SwiftUI-Plugin für das State-Makro. Die vorhandenen XCTest-Quellen sind für eine vollständige Xcode-Installation vorgesehen.

## Standard-Testeingabe

Verwende bei lokalen Portfolio-Prüfungen und sichtbaren Bedienproben immer `.local/fixtures/Vermoegen_Example.xml` als Ausgangspunkt. `python3 tools/prepare-example.py` kopiert die Beispieldatei aus Downloads in den Checkout. Die nativen IO- und SQLite-Checks verwenden sie automatisch. Importiere sie für die Bedienprobe in eine separate SQLite-Testdatenbank unter `.local`. Speichere Exporte getrennt von der Eingabedatei.

Die Beispiel-XML liegt im ignorierten Bereich `.local`. Die GitHub-Prüfungen verwenden mit `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml` den öffentlichen synthetischen Prüffall. Ergänzende Referenzfälle und unabhängige Originalvergleiche bleiben Teil des Prüfablaufs.

## Fachliche Regeln und lokale Daten

- Schreibe Bezeichner auf Englisch sowie Oberfläche und Entwicklerdokumentation auf Deutsch.
- Speichere alle Finanzwerte als Dezimalstrings oder skalierte Ganzzahlen.
- Erhalte PP-Metadaten und Referenzen beim XML-Austausch. Melde oder verweigere Transformationen, die sich im Zielformat nicht zuverlässig abbilden lassen.
- Prüfe Geschäftsregeln mit unabhängigen PP-Referenzwerten. Kennzeichne unvollständige Funktionen als solche und halte die Factory-Nachweise auf dem tatsächlich geprüften Stand.
- Lege echte XML-Dateien, Datenbanken und private Prüfarbeitsdaten unter `.local` ab. Nutze `work` für temporäre Analysen.
