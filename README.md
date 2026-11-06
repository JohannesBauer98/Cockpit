# Vermögen für macOS

Eine native Portfolio-Anwendung in **Swift und SwiftUI**. Jedes Vermögen liegt in einer eigenen lokalen SQLite-Datei. Portfolio-Performance-XML dient als Import- und Exportformat. Die App benötigt keinen Webserver, Browser oder Node-Laufzeitprozess.

Das Ziel bleibt die nachgewiesene Funktionsgleichheit mit Portfolio Performance 0.90.0. Der aktuelle Stand und noch offene Varianten stehen in `factory/features.json`. Erfolgreiche Einzelvergleiche bedeuten keine vollständige Produktparität.

## Download für macOS

[Vermögen als DMG herunterladen](https://github.com/JohannesBauer98/Cockpit/releases/latest/download/Vermoegen-macOS-arm64.dmg)

Die Testversion ist für **Apple Silicon ab macOS 14** gebaut. Öffne die DMG und ziehe **Vermögen** in den Ordner **Programme**. Die App ist lokal signiert und noch ohne Apple-Notarisierung. macOS kann den ersten Start nach dem Download blockieren. Auf der [Release-Seite](https://github.com/JohannesBauer98/Cockpit/releases/latest) findest du die Versionshinweise und den passenden Quellcode. Solange das Repository privat ist, ist dafür GitHub-Zugriff auf das Repository erforderlich.

## Bauen und starten

```sh
python3 tools/build-native.py
open dist/Vermoegen.app
```

Benötigt werden die Apple-Entwicklungswerkzeuge mit Swift. Das Buildskript verwendet auf diesem Mac das vorhandene macOS-26.5-SDK. Der neuere SDK enthält SwiftUI-Makros, deren Compiler-Plugin in der installierten Command-Line-Tools-Version fehlt. Eine vollständige Xcode-Installation ist für den hier verwendeten Build nicht erforderlich.

Beim Start wählst du ein Vermögen aus, öffnest eine vorhandene Datei oder legst ein neues Vermögen an. Als Speicherort schlägt die App `~/Library/Application Support/Vermoegen/Portfolios/` vor. Du kannst auch einen eigenen lokalen Ordner wählen. **Ablage → Vermögen schließen** führt zurück zur Auswahl. Für isolierte Entwicklung lässt sich ein anderer Datenordner über `VERMOEGEN_DATA_DIR` oder `python3 tools/build-native.py --debug --data-directory .local/native-test` festlegen.

Über **Ablage → PP-XML importieren** wird eine unverschlüsselte Portfolio-Performance-Datei übernommen. Die Quelldatei wird dabei nicht verändert. Export und Datenbanksicherung verwenden native Mac-Dateidialoge. Änderungen und Importe lassen sich über den Änderungsverlauf zurücknehmen.

## Prüfen und weiterentwickeln

Der praktische Einstieg für eigene Änderungen steht in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

```sh
python3 tools/prepare-example.py
python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
python3 tools/factory.py status
python3 tools/factory.py next
```

Die ausführbare Swift-Prüfsuite funktioniert ohne XCTest. Die IO- und Datenbankprüfungen laden die lokale Datei `.local/fixtures/Vermoegen_Example.xml`. Für GitHub und andere Checkouts mit öffentlichen Testdaten gibt es `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml`. Zusätzliche private Originalvergleiche brauchen ausdrücklich gesetzte Prüfvariablen.

Mit `python3 tools/release-native.py` werden alle nativen Prüfmodule sowohl im Debug- als auch im optimierten Release-Modus ausgeführt. Der Lauf umfasst das Vermögen-Beispiel, die öffentlichen Referenzen, die lokale OAuth-Protokollprüfung, Ansichtsdaten, Factory-Tests, App-Build und Signatur. `reference/native-checkpoint.json` erfasst die tatsächlichen Ergebnisse und die Prüfsumme der verwendeten Beispiel-XML. Der Lauf bricht ab, wenn sich dabei Quellcode oder Prüfeingaben ändern. Mit `--with-optional-checks` werden zusätzlich ausdrücklich gesetzte `PP_*`-Prüfvariablen übernommen, etwa für die private XML-Matrix oder den größeren Original-PDF-Korpus. Protokolle liegen lokal unter `.local/releases/`.

Danach den geprüften Stand lokal committen. Mit `python3 tools/package-native.py <neuer-Ausgabeordner>` lässt er sich als Mac-App, App-ZIP und Quellcode-ZIP bündeln. Das Werkzeug gleicht den Binär- und Quellhash mit dem Checkpoint ab und nimmt ausschließlich Git-Dateien in das Quellarchiv auf; private Arbeitsdaten und Datenbanken bleiben ausgeschlossen. Historische Live-Nachweise sind im Prüfbericht ausdrücklich von neu ausgeführten Prüfungen getrennt.

Der Workflow `.github/workflows/native.yml` führt die Factory-Prüfungen, öffentlichen Swift-Referenzfälle und nativen Berichtsprüfungen aus und baut die DMG. Ein gepushter Tag im Format `vMAJOR.MINOR.PATCH` veröffentlicht die Dateien nach bestandenen Prüfungen als GitHub Release. Der lokale Prüfstand in `reference/native-checkpoint.json` dokumentiert den App-Build und den Umfang der sichtbaren Bedienproben. Die echte PP-ID-Anmeldung steht weiterhin aus.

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

Lizenz und Herkunft: `LICENSE` und `NOTICE`.
