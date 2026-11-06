# Native Architektur

Vermögen ist eine **native macOS-App in Swift und SwiftUI**.

## Module

- `native/Sources/PortfolioCore`: Codable-/Sendable-Modelle, exakte Decimal-Rechnung, Kontostände, Bestände, FIFO, FX, Renditen, Risiko, Sparpläne und Wertpapierauswertungen.
- `native/Sources/PortfolioIO`: PP-XML-Import/Export mit eigenem Referenzgraphen sowie native Importvorschauen. Foundation verarbeitet XML; der Export bewahrt unbekannte Metadaten und weist nicht verlustfrei darstellbare Änderungen zurück.
- `native/Sources/PortfolioMarketData`: Kursanbieter, begrenzte URLSession-Abrufe, OAuth-Protokoll und getrennte Keychain-Dienste für Zugangsdaten.
- `native/Sources/PortfolioPersistence`: autoritative lokale SQLite-Datenbank, atomare Änderungen, Historie und Sicherung.
- `native/Sources/VermoegenApp`: deutsche SwiftUI-Oberfläche.
- `native/Checks`: ausführbare Prüfungen, da die installierten Command Line Tools keine XCTest-Laufzeit enthalten.
- `factory` und `tools/factory.py`: Funktionsinventar und Abhängigkeitsplanung; keine vollständige Paritätsbehauptung.
- `reference` und `tools/oracle`: unabhängige Original-PP-Werte und Testadapter. Java und Python werden nur von den Oracle-Entwicklungswerkzeugen verwendet, niemals von der nativen App.

## Daten und XML

Finanzwerte werden als Dezimalstrings gespeichert und mit Foundation `Decimal` berechnet. PP-Geldwerte haben Faktor 10², Stückzahlen und Kurse Faktor 10⁸. Binäre Fließkommazahlen werden für abgeleitete Renditen und Diagramme sowie an ausdrücklich originalverglichenen Provider-Grenzen verwendet: Manche PP-Anbieter skalieren einen Double-Kurs mit Faktor 10⁸. Diese Rundung wird dort nachgebildet; gespeichert wird anschließend wieder ein exakter Dezimalstring.

SQLite bleibt autoritativ; XML ist das Austauschformat. Der native Import unterstützt Formatversion 70 aus PP 0.90.0. Relative und ID-basierte Referenzen werden auf Objekte aufgelöst. Beim Export werden Definitionen in Lesereihenfolge ausgegeben und Referenzen neu berechnet. Neue Käufe/Verkäufe erzeugen Konto-/Depotpaare; auf der Kontoseite sind Stückzahl und Einheiten null beziehungsweise leer.

Unbekannte XML-Felder bleiben erhalten. Kommentare und Verarbeitungsanweisungen werden vor/nach der Wurzel, zwischen Elementen und in unveränderten Textfeldern erhalten. Ein Inventarvergleich verhindert stille Verluste bei Strukturänderungen. Mehrdeutige Änderungen kommentierter Textfelder sowie gemischter Text-/Elementinhalt werden gezielt abgewiesen. Unverändertes XML wird bytegleich zurückgegeben. Ein erneuter nativer Import prüft die modellierten Inhalte vor Ausgabe des Exports.

Pro Vermögen gibt es eine lokale SQLite-Datei und pro App-Sitzung eine aktive Datenbank. `PortfolioCatalog` speichert ausschließlich Dateiverweise, Namen und Öffnungszeitpunkte in den lokalen Einstellungen. Für neue Dateien schlägt die App `~/Library/Application Support/Vermoegen/Portfolios/` vor. Beim Umstieg erscheinen der alte zuletzt geöffnete Pfad und eine vorhandene Standarddatei `portfolio.sqlite` in der Auswahl. Die App öffnet diese Dateien erst nach einer Auswahl. Für die Weitergabe erstellt SQLite eine eigenständige Sicherungsdatei.

Private Prüfdaten und Testdatenbanken bleiben unter `.local`, temporäre Arbeitsdaten unter `work`. Im isolierten Testmodus liegt auch der Dateikatalog im gewählten Testordner. Referenzen im Repository sind synthetische Daten oder ausdrücklich gekennzeichnete öffentliche PP-Test-Fixtures.

Wertpapierattribute werden im Kernmodell als Definitionen und typisierte Werte geführt. Datum und Kurslimit verwenden ISO-Daten beziehungsweise exakte Dezimalstrings; PP-Operatoren bleiben unverändert. Andere Attributtypen und Einstellungen verbleiben im Originalgraphen. Die Oberfläche liest diese Modellwerte und benötigt keine eigene XML-Auswertung.

## Laufzeit und unabhängige Prüfung

```mermaid
flowchart LR
    UI[SwiftUI] --> Model[AppModel]
    Model --> Core[PortfolioCore · Decimal]
    Model --> IO[PortfolioIO · XML/CSV/PDF/Flex]
    Model --> Store[PortfolioPersistence]
    Store --> SQLite[(Lokale SQLite)]
    Model --> Market[PortfolioMarketData]
    Market --> HTTP[URLSession · begrenzte Antworten]
    Market --> Keys[macOS Keychain]
    IO --> Core
    Store --> Core
```

```mermaid
flowchart LR
    Factory[Factory · Umfang und Abhängigkeiten] --> Checks[Native Prüfungen]
    PP[PP 0.90.0 Original-JAR] --> Oracle[Python/Java-Oracle · nur Entwicklung]
    Oracle --> Goldens[Öffentliche synthetische Referenzen]
    Goldens --> Checks
    Checks --> Build[Native Release-Build]
    Build --> Sign[Signierte macOS-App]
```

Ältere SQLite-Snapshots besitzen neu modellierte optionale Felder zunächst nicht. `hydrateLegacyMetadata` ergänzt ausschließlich fehlende Client-Eigenschaften, Attributdefinitionen und Wertpapierattributwerte aus ihrem eingebetteten XML. Bestehende Werte, explizit leere Sammlungen, bearbeitete Buchungen und Namen bleiben autoritativ. Der Export verwendet dieselbe Regel; Roh-XML ersetzt niemals den aktuellen Datenbankstand.

Die aktive SQLite-Datei verwendet WAL. Größere JSON-Snapshots ab 1 KiB werden mit Apples LZFSE in einem versionierten Container gespeichert; vorhandene unkomprimierte Snapshots bleiben lesbar. Undo/Redo hält bis zu 30 persistente Zustände. Sicherungen werden nach dem SQLite-Backup auf DELETE-Journal umgestellt und sind ohne WAL-Sidecars eigenständig. Öffnen prüft eine bestehende Datei zunächst schreibgeschützt; Neuanlegen verwendet exklusives Erstellen, um vorhandene Dateien nicht zu überschreiben. Der letzte Projektpfad wird gespeichert. Diese Speicherpfade sind headless geprüft; die neue Datei-Neu/Öffnen-Oberfläche wurde noch nicht interaktiv beobachtet.

## Berichtsbereiche und Belegstapel

`ReportScopeSelection` speichert ausschließlich die ID des gewählten Kontos, Depots oder der Gruppe. `preparePortfolioReport` löst sie gegen den aktuellen Datenbestand auf. Gruppen werden vor der gemeinsamen Renditeberechnung gewichtet; einzelne Renditen werden nicht gemittelt. Dashboards verwenden ein materialisiertes Berechnungsdokument, sodass eigene Widget-Datenreihen innerhalb desselben Bereichs bleiben. Kurse außerhalb des Bereichs dürfen weiterhin als Benchmark dienen.

Vermögen speichert Konto- und Depotgewichte getrennt. Bei vorhandenen SQLite-Gruppen mit einem alten gemeinsamen Gewicht gilt der gespeicherte Anteil für die bisher erfassten Mitglieder, bis die Gruppe bearbeitet wird. PP-XML speichert Gruppenziele als bloße IDs. Vermögen meldet unauflösbare Überschneidungen beim Export. SQLite-Sicherungen erhalten beide Gewichte.

**Materialisierte und gewichtete Berichtsobjekte dürfen niemals gespeichert oder exportiert werden.** Ein Bearbeitungsdialog löst die Buchungs-ID immer wieder gegen `AppModel.document` auf. Der gemeinsame Scope ändert weder Buchungen noch Gruppenmitgliedschaften in SQLite. Ein Wechsel des Bereichs beendet die vorherige Berechnungsaufgabe; ihr Ergebnis wird anschließend nicht mehr veröffentlicht. Auch ein fehlgeschlagener Datenbank-Reload verwirft diese Aufgaben und die alte Übersicht.

```mermaid
flowchart LR
    Original[Autoritatives Portfolio] --> Auswahl[Berichtsbereich nach ID]
    Auswahl --> Kontext[Vorbereiteter Berechnungskontext]
    Kontext --> Berichte[Übersicht / Performance / Zahlungen]
    Kontext --> Dashboard[Materialisierte Dashboarddaten]
    Berichte --> ID[Buchungs-ID zur Bearbeitung]
    ID --> Original
```

PDF-Dateien werden nacheinander mit einem gemeinsamen Wertpapierbestand eingelesen. Fehlgeschlagene Einzelvorschauen ergänzen diesen Bestand nicht. `ImportBatchPreview` hält die unveränderten Einzelvorschauen und den gemeinsamen Bestand; `assembleImportBatch` erzeugt daraus die aktuell ausgewählte Übernahme. Ein Wertpapier bleibt verfügbar, wenn eine ausgewählte Datei darauf verweist, auch wenn die zuerst einführende Datei inzwischen abgewählt wurde.

Bankabhängige Nachbearbeitung erfolgt erst für die ausgewählten Dateien. Der bankgetrennte Commerzbank-/Comdirect-Abgleich ordnet genau eine Abrechnung und eine Steuerbehandlung nach Wertpapier und Tag zu und aktualisiert bei Käufen/Verkäufen beide Buchungsseiten. Mehrdeutige Zuordnungen verhindern die gesamte Übernahme. `transactionSourceFileIds` erhält beide Quelldateien; erneutes Auswählen beginnt immer bei den unveränderten Einzelvorschauen. Dublettenprüfung und ein gemeinsamer, revisionsgeschützter SQLite-Commit folgen danach.

## Depotdetails und Importziele

Die Depotdetailansicht materialisiert zuerst den originalen Depotfilter. Wert, historischer Einstand und Gewinn werden aus diesem Kontext in Berichtswährung abgeleitet. Ein Verrechnungskonto wird separat in seiner Kontowährung ausgewertet. Eine nicht definierte Gewinnquote bei Einstand null bleibt leer und wird erklärt.

Ein Import aus der Konto-/Depotdetailansicht übergibt nur typisierte Ziel-IDs und die Projektidentität an ein frisches Formular. Konten und Depots werden vor der Analyse erneut aufgelöst; die Vorschau bleibt ein eigener, revisionsgeprüfter Übernahmeschritt. Gleichnamige Ziele erhalten eindeutige sichtbare Zusätze. Vorschauen lösen Konto-, Depot- und Wertpapiernamen getrennt auf, sodass gleiche IDs verschiedener Objekttypen keine falsche Beschriftung erzeugen.

Die generische HTML-Kursauswertung verwendet zunächst die begrenzt originalverglichenen Spalten-, Zahlen-, Datums- und Intraday-Regeln. Explizite eigene Spaltenkonfigurationen verwenden einen getrennten bestehenden Pfad. Beide Pfade begrenzen Dokumentgröße, Tabellen und globale Zeilenanzahl und prüfen Abbruch. Die vollständige Abdeckung aller HTML-Seitenformen oder variabler URL-Makros ist damit nicht gegeben.

## Variable Kursquellen und Diagrammgrenzen

Generische HTML- und JSON-Quellen teilen einen reinen URL-Planer für die geprüfte Teilmenge der PP-Makros sowie einen begrenzten Abrufzyklus. Jede expandierte Adresse wird vor dem Abruf geprüft. Die erste gültige Zeile je Datum gewinnt; Seiten ohne neue Daten steuern den originalen Abbruchzähler. Warnungen bleiben sowohl bei historischen als auch bei aktuellen Kursen sichtbar und werden nicht als Kursmetadaten gespeichert.

Zahlungsdiagramme haben im Original eine inklusive erste Tageszeile, während der Performanceanker separat behandelt wird. `dashboardTimelineWithOpeningDay` ergänzt deshalb ausschließlich die Tagesdetailfelder im bereits materialisierten Diagrammkontext. Allgemeine Snapshots, Renditen, Risiko- und Umschlagskennzahlen verwenden weiter ihre unveränderten Daten. Die Diagramme nutzen Nettozins inklusive Zinsbelastungen und Tageszu-/abflüsse. Fehlende Umrechnungskurse bleiben als Lücke sichtbar; eine kumulierte Reihe wird nach der ersten unbekannten Zahlung nicht weiter als vollständig dargestellt.

Importvorschauen können ausdrückliche, originalbelegte `skippedItems` enthalten. Ein steuerfreier Beleg erzeugt dadurch weder eine Nullbuchung noch ein unbenutztes Wertpapier. Dateiherkunft und Auswahl bleiben im Stapel erhalten; Releaseberichte zählen finanzielle Matches und bewusste Skips getrennt.


## Getrennte Kursregeln und Diagrammauswahl

Der generische JSON-Feed trennt die originale Zahlenstring-Präfixsemantik von numerischen JSON-Werten. Ein vorgelagerter Parser prüft die belegten Präzisionsgrenzen, bevor Foundation die Eingabe normalisieren kann. Ein interner separater Pfad erhält die zuvor geprüften Regeln anderer Kursanbieter. Eurostat verwendet direkt seine originale Double-Skalierung; die Indexwerte werden nicht mehr für eine zweite JSON-Auswertung serialisiert.

Die Auswahl der 19 Client-Diagrammreihen verändert ausschließlich `CLIENT_DATA_SERIES`. Ein fehlender Wert und ein explizit leerer Wert bleiben im gespeicherten Modell unterscheidbar. Der Renderer lädt bei beiden die originalen Standardreihen; der Editor macht eine gespeicherte leere Auswahl sichtbar. Unbekannte importierte Werte bleiben geschützt. Das Zurücksetzen entfernt nur diese eine Einstellung, ohne weitere Widget-Metadaten zu verändern.

## Typisierte Diagrammprofile

`PortfolioDocument.chartProfiles` trägt Profile der PP-Sets `PerformanceChartView-PICKER` und `StatementOfAssetsHistoryView-PICKER`. `ChartProfile` enthält ID, Set, Namen, unveränderten `seriesWire`, Quellpfad und Schutzstatus. Die UI verwendet diese Core-Typen; `ChartProfilesXML` besitzt die PP-Konfigurationsabbildung und Referenzprüfung. Legacy-Hydrierung ergänzt nur bisher fehlende Profile aus eingebettetem XML und setzt Metadatenversion 1; vorhandene, auch explizit leere Listen bleiben autoritativ.

Anlegen, Umbenennen, Reihenfolge und Sichtbarkeit sind für erkannte Datensätze bearbeitbar. Performanceprofile unterstützen Gesamtlinie und vorhandene Benchmarkwertpapiere, Assetprofile die 19 bekannten Client-Reihen. Unbekannte Reihen/Stile sowie mehrdeutige Sets bleiben erhalten und geschützt. Löschen prüft Dashboard-Referenzen einschließlich Original-Rohdaten konservativ. Ein bereits hängender Originalverweis darf nur am unveränderten ursprünglichen Widget weiterbestehen. Die native Erhaltung unbekannter XML-Kinder ist von Originalkompatibilität getrennt: PP 0.90.0 lehnt solche Kinder ab.

Vor dem SQLite-Commit führen Profiländerungen dieselbe `ExportGraph.emit`-Vorprüfung wie der spätere XML-Export aus. Dadurch werden Kommentarverluste und entfernte Aliasziele bereits beim Speichern abgewiesen; erhaltene Aliasverweise dürfen weiterhin sicher umgeordnet werden. Die Prüfung ergänzt die typisierten Profil-/Dashboardreferenzen.

## Unicode an der JSON-Providergrenze

JSON-Filter vergleichen Strings und Schlüssel anhand exakter UTF-16-Codeeinheiten, entsprechend dem geprüften Java-Pfad. Vor Foundation prüft ein begrenzter Scanner Schlüssel innerhalb jedes Objekts: Doppelte Namen und unterschiedliche, kanonisch gleichwertige Schreibweisen werden abgewiesen, weil Foundation und PP sonst verschiedene Werte auswählen beziehungsweise zusammenfallen lassen. Gleiche Namen in getrennten Objekten sind zulässig. Eingabelänge, Tiefe, Token-/Schlüsselanzahl und Cancellation werden begrenzt.

Unicode und Escapes in JSON-Daten sind unterstützt. Unicode-/Steuerzeichen-Escapes in Filterprädikaten sowie nicht implementierte Operatoren bleiben ausdrücklich abgewiesen. Die getrennten Zahlen-/Faktorgrenzen gelten weiter. Diese Regeln ersetzen keine allgemeine JSONPath-Kompatibilität und verändern nicht die separaten numerischen Verträge anderer Anbieter.

## Expliziter CSV-FX-Modus

`CSVMapping.columns` ergänzt drei optionale Felder `gross`, `currencyGross`, `exchangeRate`; die öffentliche Vorschau-API bleibt unverändert. BUY/SELL/DELIVERY_INBOUND/OUTBOUND verwenden explizites Brutto und einen Kurs in Richtung Fremdwährung→Buchungswährung. `CSVFX` prüft den vollständigen Feldsatz, originale Währungscodes, numerische Grenzen und die typabhängige Netto-/Kostenformel. Lieferung benötigt nur ein Depot, während andere Buchungen weiterhin ein Konto benötigen. Account-FX verlangt ein vorhandenes Wertpapier in Bruttowährung; accounttypabhängig ausgelassene Kosten werden sichtbar gewarnt. Er übernimmt die geprüfte Original-Double-Centrundung, leitet aber keine fehlenden Kurse ab und schreibt widersprüchliches Fremdwährungsbrutto nicht um.

`parseCSV` arbeitet je Zeile auf einer Kopie der Vorschau. Erst eine vollständig angelegte, gültige Einzel- oder Gegenbuchung veröffentlicht die Zeile; Fehler bleiben in der Gesamtvorschau sichtbar und blockieren den vorhandenen AppModel-Commit. Fehlende/leere CSV-Notizen werden gezielt auf nil normalisiert, ohne den XML-Metadatenvergleich aufzuweichen.

## Originale Rundung und native Darstellung

Kreuzkurse verwenden die originale Reihenfolge: inverse Teilreihe auf zehn Nachkommastellen HALF_DOWN, anschließend Multiplikation mit der direkten Teilreihe. Ein Datum vor dem ersten benötigten Kurs bleibt nativ unbekannt; zukünftige Kurse werden nicht rückwirkend verwendet.

Gespeicherte Chartprofile werden ohne Änderung ihrer Wirewerte interpretiert. Strichart, Fläche, Linienbreite und Vorzeichenfarbe sind getrennte Werte. Der Profilrenderer ordnet Balken vor Linien und innerhalb eines Typs in umgekehrter Wire-Reihenfolge an; die Legende bleibt in gespeicherter Reihenfolge. Zahlungsbalken werden nicht gestapelt. Die übrigen Diagramme behalten ihren eigenen Darstellungsvertrag.

Die Headless-Ansichtsprüfung baut jetzt auch PortfolioPersistence als echtes Swift-Modul und verwendet für Commit-Prüfungen AppModel mit einem ausdrücklich übergebenen temporären Store. Der normale App-Start bleibt für gespeicherte Projektpfade, Anmeldung und Hintergrundaufgaben zuständig.

## Typisierte CSV-Übertragsziele

`CSVTransferTargets` kapselt zwei konkrete `Account`- oder `Portfolio`-Objekte. `CSVMapping` transportiert außerdem das tatsächlich ausgewählte Hauptkonto/-depot, sodass befüllte Zielspalten aller Zeilen vor der Vorschau geprüft werden. `BookingImportTargets.csvTransfers` löst aktuelle IDs in der geöffneten Datei auf und verweigert fehlende/identische Ziele. Der Parser erzeugt atomare Gegenbuchungen; der bestehende revisionsgebundene AppModel-Commit speichert die gesamte Vorschau als einen rückgängig machbaren SQLite-Schritt.

`DashboardMonthlyHeatmapReport` nutzt den vorhandenen Dashboard-Cache und kumulative Renditeindizes für Monats-/Jahresfaktoren. Vergleichsreihe und Berichtsgrenzen werden vor der Tabellenbildung aufgelöst. Nicht belegte Renditen bleiben optionale Werte und verhindern falsche Folgekennzahlen; Darstellung und Berechnung bleiben getrennt.
