# Vermögen für macOS

Eine native Portfolio-Anwendung in **Swift und SwiftUI**. Die Daten liegen in einer lokalen SQLite-Datenbank. Portfolio-Performance-XML dient als Import- und Exportformat. Die App benötigt keinen Webserver, Browser oder Node-Laufzeitprozess.

Das Ziel bleibt die nachgewiesene Funktionsgleichheit mit Portfolio Performance 0.90.0. Der aktuelle Stand und noch offene Varianten stehen in `factory/features.json`. Erfolgreiche Einzelvergleiche bedeuten keine vollständige Produktparität.

## Bauen und starten

```sh
python3 tools/build-native.py
open dist/Vermoegen.app
```

Benötigt werden die Apple-Entwicklungswerkzeuge mit Swift. Das Buildskript verwendet auf diesem Mac das vorhandene macOS-26.5-SDK. Der neuere SDK enthält SwiftUI-Makros, deren Compiler-Plugin in der installierten Command-Line-Tools-Version fehlt. Eine vollständige Xcode-Installation ist für den hier verwendeten Build nicht erforderlich.

Die lokale Anwendung speichert standardmäßig unter `~/Library/Application Support/Vermoegen/portfolio.sqlite`. Für isolierte Entwicklung lässt sich ein anderer Ordner über `VERMOEGEN_DATA_DIR` oder `python3 tools/build-native.py --debug --data-directory .local/native-test` festlegen.

Über **Ablage → PP-XML importieren** wird eine unverschlüsselte Portfolio-Performance-Datei übernommen. Die Quelldatei wird dabei nicht verändert. Export und Datenbanksicherung verwenden native Mac-Dateidialoge. Änderungen und Importe lassen sich über den Änderungsverlauf zurücknehmen.

## Prüfen und weiterentwickeln

Der praktische Einstieg für eigene Änderungen steht in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

```sh
python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
python3 tools/factory.py status
python3 tools/factory.py next
```

Die ausführbare Swift-Prüfsuite funktioniert auch ohne XCTest. Sie prüft Geschäftsregeln, Datenbanktransaktionen, XML-Referenzen und unabhängige Vergleichswerte des Originalprogramms. Private Referenzdateien werden ausschließlich über ausdrücklich gesetzte Umgebungsvariablen eingebunden und nicht eingecheckt.

Mit `python3 tools/release-native.py` werden alle nativen Prüfmodule sowohl im Debug- als auch im optimierten Release-Modus ausgeführt. Danach werden Ansichtsdaten, Factory-Tests, Release-Build und Signatur geprüft und anschließend `reference/native-checkpoint.json` automatisch mit den tatsächlichen Ergebnissen und Hashes geschrieben. Der Lauf bricht ab, wenn sich währenddessen Quellcode oder Referenzen ändern. Standardmäßig laufen die mitgelieferten öffentlichen Referenzen und die lokale OAuth-Protokollprüfung. Mit `--with-optional-checks` werden zusätzlich ausdrücklich gesetzte `PP_*`-Prüfvariablen übernommen, etwa für die private XML-Matrix oder den größeren Original-PDF-Korpus. Ein einzelnes `PP_CHECK_MODULES`-Modul kann keinen Release bestätigen. Protokolle bleiben lokal unter `.local/releases/`.

Danach den geprüften Stand lokal committen. Mit `python3 tools/package-native.py <neuer-Ausgabeordner>` lässt er sich als Mac-App, App-ZIP und Quellcode-ZIP bündeln. Das Werkzeug gleicht den Binär- und Quellhash mit dem Checkpoint ab und nimmt ausschließlich Git-Dateien in das Quellarchiv auf; private Arbeitsdaten und Datenbanken bleiben ausgeschlossen. Historische Live-Nachweise sind im Prüfbericht ausdrücklich von neu ausgeführten Prüfungen getrennt.

Der Workflow `.github/workflows/native.yml` führt bei einem späteren GitHub-Push die Factory-Prüfungen, öffentlichen Swift-Referenzfälle, nativen Berichtsprüfungen und den App-Build automatisch aus. Er veröffentlicht nichts. Der lokale Release-Prüfstand steht in `reference/native-checkpoint.json`; eine Bildschirmprüfung und die echte PP-ID-Anmeldung sind darin ausdrücklich als noch offen vermerkt.

Für lokale Entwicklerwerkzeuge gibt es `python3 tools/run-native.py PortfolioCLI`. Beispielsweise prüft `python3 tools/run-native.py PortfolioCLI quotes PP NVD.F EUR 2026-10-01` den öffentlichen PP-Beispielkursabruf, ohne Portfolio oder Anmeldung zu benötigen. `python3 tools/run-native.py PortfolioCLI search COINGECKO bitcoin` prüft eine öffentliche Suche; `search TWELVEDATA AAPL --demo` nutzt den offiziell dokumentierten Demo-Zugang. Persönliche API-Schlüssel werden in der App über den macOS-Schlüsselbund verwaltet, nicht als CLI-Argument.

| Verzeichnis | Aufgabe |
|---|---|
| `native/Sources/PortfolioCore` | Dezimalwerte, Bewertung, Renditen, Risiken, Sparpläne und weitere Fachlogik |
| `native/Sources/PortfolioIO` | PP-XML, CSV und Belegparser |
| `native/Sources/PortfolioPersistence` | SQLite, atomare Speicherung, Rückgängig und Buchungskonsistenz |
| `native/Sources/PortfolioMarketData` | Wechselkurse, Kursanbieter, Wertpapiersuche und Dividendenereignisse |
| `native/Sources/VermoegenApp` | Native Oberfläche, Dateidialoge und Anwendungszustand |
| `native/Checks` | Ohne Xcode IDE ausführbare Swift-Prüfungen |
| `factory`, `docs`, `reference` | Spezifikationen, Agentenaufträge und nachprüfbare Referenzen |
| `tools/oracle` | Unabhängiger Vergleich mit dem tatsächlichen PP-0.90.0-Programm |

Die frühere Web-Entwicklung wurde auf ausdrücklichen Wunsch beendet. Ihr Prototyp liegt ausschließlich im ignorierten Arbeitsarchiv `work/web-prototype`; er ist kein Bestandteil der Mac-Anwendung.

Lizenz und Herkunft: `LICENSE` und `NOTICE`.
