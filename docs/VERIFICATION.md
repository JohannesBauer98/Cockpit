# Unabhängige Prüfung der nativen Anwendung

Die ausgelieferte App besteht ausschließlich aus Swift/SwiftUI und SQLite. Die Entwicklungs-Oracle lädt das installierte Original-JAR von **Portfolio Performance 0.90.0**; Java, ECJ und Python gehören nicht zur App. Der abgelegte Webprototyp und historische TypeScript-Vergleiche sind keine Nachweise für die native Implementierung.

## Native Prüfungen

```sh
python3 tools/check-native.py
python3 tools/factory.py check
python3 -m unittest discover -s factory -p 'test_*.py'
```

`PortfolioChecks` prüft die nativen Module mit echten Geschäftsinvarianten und aufgezeichneten Originalwerten. Das ausführbare Prüfprogramm benötigt keine XCTest-Laufzeit. `native/Checks/IOChecks.swift` vergleicht Kontostand, Stückzahl, Kurs, Positionswert, Gesamtwert, IRR und TWR des synthetischen XML unmittelbar mit dem Original-JSON. Geld-/Stückwerte werden dezimal exakt verglichen; die Renditetoleranz beträgt 0,00000001 Prozentpunkte. Nach erfolgreichem Vergleich entsteht `.local/oracle/synthetic.native.comparison.json`.

`reference/synthetic.native.comparison.json` ist der aufgezeichnete native Vergleich. Weitere native Prüfungen behandeln XML-Referenzgraphen, neue Gegenbuchungen, unbekannte Metadaten, Ereignisse, Feed-Einstellungen, Aktiensplits, CSV und IB Flex. `reference/synthetic-extended.pp-0.90.0.json` enthält Originalwerte für Risiko und Einzelwertpapierperformance; `native/Checks/CoreChecks.swift` prüft sie. `reference/fx-security.pp-0.90.0.json` ergänzt einen Fremdwährungseingang mit transaktionsspezifischem GROSS_VALUE-Kurs. `reference/short-trade.pp-0.90.0.json` enthält einen abgeschlossenen Leerverkauf mit Gewinn, Haltedauer und IRR aus dem Original-TradeCollector. Dieser optionale Originalbericht wird mit `PP_ORACLE_TRADES=1 python3 tools/oracle/run.py reference/short-trade.xml 2025-01-01` erzeugt.

## Original-Oracle reproduzieren

```sh
mkdir -p .local/oracle
curl -fL https://repo.maven.apache.org/maven2/org/eclipse/jdt/ecj/3.39.0/ecj-3.39.0.jar -o .local/oracle/ecj-3.39.0.jar
python3 tools/oracle/run.py reference/synthetic.xml 2025-06-30 2024-12-31 > .local/oracle/check.json
```

ECJ 3.39.0 ist mit SHA256 `01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948` fest geprüft. Der verwendete PP-Kern hat SHA256 `0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8`. Alternative Installationen können `PP_PLUGINS`, `JAVA_HOME` und `PP_ECJ` setzen. Ausgabeprovenienz enthält die Hashes von Eingabe, JAR, Harness und Compiler sowie den Ausführungszeitpunkt.

`python3 tools/oracle/run.py <XML> <Enddatum> [Startdatum] [EZB-XML]` liefert Geld in 10² sowie Kurse/Stückzahlen in 10⁸. IRR/TWR sind Verhältniswerte. Periodenbeginn ist exklusiv, Ende inklusiv. Ein optionales EZB-Historien-XML liefert gemeinsame Eingabekurse, jeweils den letzten verfügbaren Kurs am oder vor dem Stichtag. Fehlende benötigte FX-Daten führen zum Fehler. Ein erzeugtes Original-JSON allein ist noch kein bestandener Vergleich.

## Importparser

Die sechzig öffentlichen Bank-Text-Fixtures und drei synthetische IB-Berichte unter `reference/importers/` werden im normalen nativen Prüflauf gegen Original-Parserausgaben verglichen. Quellen und EPL-Lizenz stehen dort in `NOTICE.md` und `LICENSE-PP.txt`.

Für das ausgewählte Kauf-/Verkauf-/Sparplan-/Dividenden-Korpus der sieben Banken muss das Quellarchiv des Tags 0.90.0 unter `work/pp-0.90.0` liegen:

```sh
python3 tools/oracle/regenerate-corpus.py
PP_PDF_CORPUS=1 python3 tools/check-native.py
```

Der erste Befehl führt die Originalparser über Python und Java aus, der zweite die nativen Swift-Regeln. `reference/native-pdf-corpus.comparison.json` dokumentiert 497 Eingaben: 413 Übereinstimmungen, 84 ausdrücklich nicht unterstützte Varianten, keine Abweichung unter akzeptierten Eingaben und keine Regression einer zuvor akzeptierten Datei. Der Bericht enthält zusätzlich SHA256-Hashes der geprüften nativen Parser und Vergleicher. Aufgeteilt sind dies Trade Republic 77/87, Scalable Capital 41/41, Baader Bank 88/94, ING 56/57, DKB 37/43, Comdirect 42/96 und Consorsbank 72/79. Verglichen werden Art, Datum, Betrag, Währung, Stückzahl, Gebühren, Steuern, ISIN, Wertpapierwährung sowie alle nach Typ/Währung/Forexwährung/Kurs aggregierten Units mit Original- und Fremdwährungsbeträgen. Unterschiedliche Aufteilungen gleicher Unit-Typen werden zusammengezählt; reine Null-Einheiten haben keine finanzielle Wirkung. Das ist keine vollständige Bank- oder PDF-Parität; 135 weitere registrierte PP-Adapter sind nicht implementiert.

`python3 tools/oracle/regenerate-fixtures.py` erneuert die kleinen öffentlichen Original-Goldens. Die englischen, französischen und niederländischen Layoutregeln normalisieren dokumentierte Feldbezeichnungen. Unbekannte Korrekturbelege, noch nicht aufgelöste Steuer-/Teilbuchungen oder widersprüchliche Beträge bleiben Fehler. Der native Kurs-CSV-Import prüft Kalendertage, acht Dezimalstellen und Konflikte doppelter Kursdaten; diese CSV-Prüfungen sind Invarianten, keine Original-PP-Paritätsbehauptung.

## Private Referenz und Grenzen

Private XML-Dateien, EZB-Eingaben und Vergleichsausgaben bleiben unter `.local`; keine privaten Daten werden ins Repository kopiert. Der native Prüflauf kann ein ausdrücklich gewähltes Beispiel mit `PP_EXAMPLE_FILE`, `PP_ORACLE_FILE` und `PP_ECB_FILE` vergleichen. Ohne diese Variablen werden keine privaten Dateien automatisch gelesen. Die ehemalige verschlüsselte Datei und der iCloud-Pfad sind ausgeschlossen.

Das autorisierte Beispiel wurde mit 27 Konten und 20 Positionen verglichen. Zusätzlich wurden nativ exportierte neue und bearbeitete XML-Dateien durch das Original geladen. Der private Jahresvergleich umfasst Gesamtwert, IRR und TWR mit gemeinsamen EZB-Kursen. Artefakte bleiben ausschließlich unter `.local/oracle`. Weitere Geschäftsfälle benötigen eigene unabhängige Nachweise; die Factory bleibt ausdrücklich bei `fullParity: false`.

## Kalender und Online-Zugang

`reference/calendars.native.comparison.json` dokumentiert den vom Core-Agent ausgeführten Tagesvergleich: 384.605 Kalender-/Datumspaare von 1950 bis 2030, 13 Kalendercodes, keine Abweichung. Java- und Swift-Vergleichsharness liegen unter `tools/oracle/PPCalendarDump.java` und `CalendarCheck.swift`; der Bericht fixiert Quell-, Fixture-, Harness- und JAR-Prüfsummen der geprüften Revision. Der große generierte Tagesdatensatz bleibt unter `work`. Nicht unterstützte Börsenkalender werden ausdrücklich gemeldet.

PP-ID-OAuth mit PKCE, Callback-Prüfung, Keychain-Speicherung und PP-Kursadapter ist nativ implementiert. Der echte anonyme PP-Sample-Abruf über `python3 tools/run-native.py PortfolioCLI quotes PP NVD.F EUR 2026-10-01` lieferte am 05.11.2026 29 Kurse vom 28.09.2026 bis 05.11.2026 (Root-Lauf, Protokoll `work/live-pp-quotes.log`). Dies belegt den nativen Netzwerkpfad; die Kurswerte wurden dabei nicht unabhängig gegengeprüft. Der interaktive Login und ein authentifizierter Live-Abruf sind wegen der gesperrten macOS-Sitzung noch nicht geprüft. Die vorhandenen Parser-/Protokollprüfungen ersetzen diesen Ablauf nicht; keine Login-Parität wird behauptet.

Die Originalberichte `reference/crossing-trade.pp-0.90.0.json` und `reference/crossing-long-trade.pp-0.90.0.json` weisen Trades über den Nullbestand hinweg mit `TradeCollectorException` ab. Die native anteilige Aufteilung ist eine separat geprüfte Erweiterung, keine behauptete PP-Parität. `reference/taxonomy-allocation.pp-0.90.0.json` liefert originale Soll-/Ist-Werte für Teilgewichte und direkte Zuordnungen an Elternkategorien.

## XML-Kommentare und typisierte Attribute

`reference/xml-trivia.xml` wurde nativ exportiert und vom Original erfolgreich geladen. Kontostände, Positionen und Renditen stimmen mit dem synthetischen Ausgangsfall überein; Kommentare/Verarbeitungsanweisungen werden in den nativen Prüfungen nach Inhalt, Anzahl und Position geprüft. Mehrdeutige Textänderungen sowie Strukturänderungen, die solche Inhalte entfernen würden, werden abgewiesen.

`reference/security-attributes.pp-0.90.0.json` und `reference/security-attributes-edited.pp-0.90.0.json` sind echte PP-Ausgaben für die ursprüngliche und nativ bearbeitete synthetische Attributdatei. Die nativen Prüfungen vergleichen Definitionen, Datumswerte, die belegten relationalen Operatoren und Kurslimits im Maßstab 10⁸. Bearbeitung/Neuanlage, unveränderte unbekannte Typen, andere Zielklassen und nil-Kompatibilität sind zusätzlich geprüft. Das ist keine vollständige Parität aller PP-Attributkonverter.

Die Root-Protokollprüfung mit `PP_LOCAL_OAUTH_CHECK=1 python3 tools/check-native.py` umfasst einen echten lokalen TCP-Callback (falscher State 400, richtiger State 200), simulierten Codeaustausch, Abbruch, Refreshrotation, Cache, Widerruf und Logout-Race. Sie verwendet weder Browser noch echten Identitätsanbieter oder Keychain. Der echte interaktive Login bleibt ungeprüft.

Die kleine öffentliche Regression umfasst jetzt 60 Bankbelege und drei synthetische Flex-Statements. Neue Beispiele decken DKB-Rückzahlungen und Stückzinsen, Consors-WKN-Belege und Fremdwährungsdividenden sowie Comdirect-FX-Geschäfte und Steuererstattungen ab. Für Belege ohne ISIN wird zusätzlich die Original-WKN verglichen. Der Testkontext verwendet die Original-Kontowährung; eine abweichende reale Zielkontowährung wird weiterhin abgewiesen.

`native/Checks/SecurityAttributeChecks.swift` prüft außerdem ältere Codable-Snapshots mit fehlenden optionalen Metadaten: Hydration und Export bewahren Originaleigenschaften/-attribute, lassen explizit leere Werte unverändert und überschreiben keine bearbeiteten Buchungen. Die vier nicht unterstützten Flex-Abschnitte Transfer/FxTransaction/OptionEAE/SLBActivity werden auch neben einer gültigen Kontobuchung erkannt und sperren die ganze Vorschau. Das aktuelle Gapinventar steht in `docs/IMPORT_GAPS.md`.

Die Flex-Goldens umfassen CorporateAction-Ein-/Auslieferungen, Kauf/Verkauf, SalesTax und beide Richtungen eines CASH-Währungswechsels einschließlich separater Gebühren/Steuern. `PdfOracle.java` gibt bei AccountTransferEntry ausdrücklich beide Kontotransaktionen aus. Der native Export `reference/ibflex-transfer-export.xml` wurde zusätzlich vom PP-Original geladen; dessen Referenzbericht belegt −50,25 EUR und 54,75 USD Kontostand. Die nativen Prüfungen vergleichen diese Werte und den XML-Rundlauf der Gegenbuchungs-Units. Andere Transfer-/FxTransaction-Berichtsabschnitte bleiben gesperrt.

Der zweite Importbatch wurde mit 720 nativen Prüfungen abgeschlossen (67 Core, 564 XML/Import einschließlich 413 großer PDF-Korpusfälle, 46 Datenbank, 38 Marktdaten, 5 Anmeldeprüfungen; keine private Matrix in diesem Lauf). Diese Zählung bezeichnet den geprüften Entwicklungsstand, keine vollständige Funktionsparität. Die ausführbaren Checks bleiben maßgeblich, wenn weitere Module ergänzt werden.
