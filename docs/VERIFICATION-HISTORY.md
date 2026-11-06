# Historische native Prüfläufe

Archiviert nach Checkpoint `9085452`, vor dem Comdirect-Erweiterungscheckpoint. Die folgenden Mengen und Funktionsgrenzen beziehen sich auf ältere Entwicklungsstände. Maßgeblich für den aktuellen Prüfvertrag ist `VERIFICATION.md`; für den ausgelieferten Build `reference/native-checkpoint.json`.

# Unabhängige Prüfung der nativen Anwendung

Die ausgelieferte App besteht ausschließlich aus Swift/SwiftUI und SQLite. Die Entwicklungs-Oracle lädt das installierte Original-JAR von **Portfolio Performance 0.90.0**; Java, ECJ und Python gehören nicht zur App. Der abgelegte Webprototyp und historische TypeScript-Vergleiche sind keine Nachweise für die native Implementierung.

## Aktueller Prüfstand

Aktueller nativer Release: **1291 Prüfungen** (137 Core, 812 XML/Import, 60 Datenbank, 204 Marktdaten, sieben Anmeldung, 71 private Originalvergleiche) und **115 Headless-Prüfungen der Ansichtslogik**. Release-Build und Ad-hoc-Signatur sind geprüft; Hashes und Einschränkungen stehen in `reference/native-checkpoint.json`. Dieser Lauf enthält den großen PDF-Korpus, die private XML-/EZB-Matrix und 39 öffentliche AMFI-Stichproben. Die Bildschirmprüfung bleibt wegen der gesperrten macOS-Sitzung offen. Ältere Zählungen weiter unten sind historische, auf den jeweils beschriebenen Batch begrenzte Nachweise, keine aktuelle Gesamtzählung.

Der aktuelle große PDF-Korpus umfasst 463/562 akzeptierte Fälle aus neun Banken; alle früher akzeptierten 443 Fälle bleiben erhalten. 30 Commerzbank-Einzelbelege und 21 Mehrdatei-/Auswahlprüfungen sind zusätzlich in der kleinen Regression gesichert. `reference/native-commerzbank-batch.comparison.json` verknüpft fünf Original-Mehrdateiszenarien mit Quellen- und Loghashes. Verkauf und Steuer werden in eine Nettobuchung mit Steuer-Unit überführt; bei Dividenden bleiben vorhandene FX-Units erhalten. Beide Dateien bleiben als Herkunft sichtbar. Ausschließen und Wiederauswählen beginnt stets bei unveränderten Einzelvorschauen.

Original-PP korrigiert bei doppelten Hauptbelegen nur den ersten; nativ blockiert diese Mehrdeutigkeit ausdrücklich. Ein separater Originalfall belegt die Reihenfolgeabhängigkeit der neu angelegten Wertpapierwährung: zuerst gelesene EUR-Steuerbehandlung ergibt eine EUR-Kennung, sodass die spätere Dividende ohne FX-Unit gebucht wird; Dividende zuerst ergibt USD mit FX-Units. Beide ausgewiesenen Varianten sind verglichen. Mehrfachbelege innerhalb einer PDF, nicht zuordenbare FX-Anpassungen, Nullsteuer-Korrekturbelege und automatische Steuererstattungsverrechnung bleiben offen.

`reference/native-additional-public-feeds.comparison.json` ergänzt acht Original-Bitfinex/MEXC-Parserzeilen und 39 exakte öffentliche AMFI-NAV-Stichproben aus 14.196 Originalfonds. Die drei synthetischen AMFI-Fonds und vier ISIN-Positionen haben zwölf native Parserchecks. Liveabrufe sind separat gekennzeichnet; MEXC liefert maximal 500 Tage, AMFI nur den zuletzt veröffentlichten NAV. Der native Bitfinex-Aufruf verwendet dokumentierte Millisekunden statt der Originalsekunden; das ist eine ausdrückliche Transportkorrektur, keine identische Anfragebehauptung.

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

Die 114 öffentlichen Bank-Text-Fixtures und drei synthetische IB-Berichte unter `reference/importers/` werden im normalen nativen Prüflauf gegen Original-Parserausgaben verglichen. Quellen und EPL-Lizenz stehen dort in `NOTICE.md` und `LICENSE-PP.txt`.

Für das ausgewählte Kauf-/Verkauf-/Sparplan-/Dividenden-Korpus der acht Bankfamilien muss das Quellarchiv des Tags 0.90.0 unter `work/pp-0.90.0` liegen:

```sh
python3 tools/oracle/regenerate-corpus.py
PP_PDF_CORPUS=1 python3 tools/check-native.py
```

Der erste Befehl führt die Originalparser über Python und Java aus, der zweite die nativen Swift-Regeln. `reference/native-pdf-corpus.comparison.json` dokumentiert 539 Eingaben: 443 Übereinstimmungen, 96 ausdrücklich nicht unterstützte Varianten, keine Abweichung unter akzeptierten Eingaben und keine Regression einer zuvor akzeptierten Datei. Der Bericht enthält zusätzlich SHA256-Hashes der geprüften nativen Parser und Vergleicher. Aufgeteilt sind dies Trade Republic 79/87, Scalable Capital 41/41, Baader Bank 89/94, ING 56/57, DKB 37/43, Comdirect 42/96 Consorsbank 72/79 und S Broker/Sparkasse 27/42. Verglichen werden Art, Datum, Betrag, Währung, Stückzahl, Gebühren, Steuern, ISIN, Wertpapierwährung sowie alle nach Typ/Währung/Forexwährung/Kurs aggregierten Units mit Original- und Fremdwährungsbeträgen. Unterschiedliche Aufteilungen gleicher Unit-Typen werden zusammengezählt; reine Null-Einheiten haben keine finanzielle Wirkung. Das ist keine vollständige Bank- oder PDF-Parität; 134 weitere registrierte PP-Adapter sind nicht implementiert.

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

Die kleine öffentliche Regression umfasst jetzt 114 Bankbelege und drei synthetische Flex-Statements. Neue Beispiele decken DKB-Rückzahlungen und Stückzinsen, Consors-WKN-Belege und Fremdwährungsdividenden sowie Comdirect-FX-Geschäfte und Steuererstattungen ab. Für Belege ohne ISIN wird zusätzlich die Original-WKN verglichen. Der Testkontext verwendet die Original-Kontowährung; eine abweichende reale Zielkontowährung wird weiterhin abgewiesen.

`native/Checks/SecurityAttributeChecks.swift` prüft außerdem ältere Codable-Snapshots mit fehlenden optionalen Metadaten: Hydration und Export bewahren Originaleigenschaften/-attribute, lassen explizit leere Werte unverändert und überschreiben keine bearbeiteten Buchungen. Die vier nicht unterstützten Flex-Abschnitte Transfer/FxTransaction/OptionEAE/SLBActivity werden auch neben einer gültigen Kontobuchung erkannt und sperren die ganze Vorschau. Das aktuelle Gapinventar steht in `docs/IMPORT_GAPS.md`.

Die Flex-Goldens umfassen CorporateAction-Ein-/Auslieferungen, Kauf/Verkauf, SalesTax und beide Richtungen eines CASH-Währungswechsels einschließlich separater Gebühren/Steuern. `PdfOracle.java` gibt bei AccountTransferEntry ausdrücklich beide Kontotransaktionen aus. Der native Export `reference/ibflex-transfer-export.xml` wurde zusätzlich vom PP-Original geladen; dessen Referenzbericht belegt −50,25 EUR und 54,75 USD Kontostand. Die nativen Prüfungen vergleichen diese Werte und den XML-Rundlauf der Gegenbuchungs-Units. Andere Transfer-/FxTransaction-Berichtsabschnitte bleiben gesperrt.

Der zweite Importbatch wurde mit 720 nativen Prüfungen abgeschlossen (67 Core, 564 XML/Import einschließlich 413 großer PDF-Korpusfälle, 46 Datenbank, 38 Marktdaten, 5 Anmeldeprüfungen; keine private Matrix in diesem Lauf). Diese Zählung bezeichnet den geprüften Entwicklungsstand, keine vollständige Funktionsparität. Die ausführbaren Checks bleiben maßgeblich, wenn weitere Module ergänzt werden.

Der dritte Importbatch ergänzt 16 TR-Zinsabrechnungen (deutsche sowie englische, französische, italienische und spanische Layouts), eine separate FX-Steuerkorrektur und die Baader-Zeichnung. Zinsabschnitte werden einzeln und zusammen gegen die Kontogutschrift geprüft. Diese zusätzlichen Zins-/Steuerbelege liegen außerhalb der 497 nach Kauf/Verkauf/Dividende/Sparplan ausgewählten Korpusdateien; sie sind in den 87 öffentlichen Regressionen enthalten.

`reference/import-rejections/` enthält zwei ausdrücklich gesperrte öffentliche Gegenbeispiele samt Originalausgaben. TR-Verkauf11 wird schon vom Original als nicht unterstützte Korrektur markiert. TR-Dividende19 führt im Original zu Dividende 116,92 EUR plus Erstattung 14,06 EUR trotz ausgewiesener Gesamtgutschrift 116,92 EUR. Nativ verhindert der Brutto-/Nettoabgleich eine solche widersprüchliche Übernahme; dies ist keine Behauptung identischer Fehlerbehandlung.

Der Root-Agent hat das autorisierte Beispiel über PortfolioCLI nach neuer LZFSE-SQLite und zurück nach XML geführt und erneut mit dem Original-JAR geladen. Der Vergleich der sieben Sektionen Datum, Basiswährung, Einheiten, Anzahlen, Kontostände, Positionen und Performance wurde anschließend erneut ausgeführt: alle identisch. `reference/native-compressed-roundtrip.comparison.json` enthält ausschließlich Vergleichsmetadaten/Hashes; private Eingaben und Ausgaben bleiben unter `.local`. Der Snapshot benötigt 2.021.064 statt 17.672.754 JSON-Bytes.

Weitere native Root-Liveabrufe: BINANCE BTCEUR 36 Tageskurse, BINANCEUSDSMFUTURE BTCUSDT 36, MFAPI 119551 INR 3344 und TWELVEDATA AAPL USD 26 mit öffentlichem Demo-Schlüssel. Protokolle liegen unter `work/live-{binance,binance-futures,mfapi,twelvedata}-quotes.log`. Dies belegt Netzwerk und Parser, keinen unabhängigen Vergleich sämtlicher Marktpreise und noch keine interaktive UI-Prüfung dieser Freischaltungen.

## Original-ECB-Kursparser

`python3 tools/oracle/run-quotes.py <ECB-SDMX-XML>` ruft über `QuoteOracle.java` die private Methode `ECBDataPortalQuoteFeed.extractQuotes(String, QuoteFeedData)` aus dem installierten PP-0.90.0-JAR auf. Dieser Standardmodus führt keine Netzwerkabfrage und keine native Parserlogik aus. Ausgabe: `quotes` mit ISO-Datum und skaliertem `value`, `quoteScale: 100000000`, Fehlerliste sowie Eingabe-/JAR-/Harness-/Compiler-Hashes. Originalfehler führen zu einem fehlgeschlagenen Prozess.

Der erste ausgeführte öffentliche €STR-Lauf (`.local/public-ecb-estr.xml`) lieferte 1819 Originalkurse vom 01.10.2019 bis 05.11.2026. Die unveränderte Originalausgabe liegt unter `.local/oracle/public-ecb-estr.pp.json`; sie wurde inzwischen vollständig mit dem nativen Parser verglichen (siehe integrierter Nachweis unten).

Sieben weitere Original-TR-Steuerabrechnungen/Optimierungen sind im öffentlichen Satz enthalten, darunter österreichische ausschüttungsgleiche Erträge. Der abschließende eigene Lauf dieses Importstandes bestand 784 Prüfungen (88 Core, 599 XML/Import, 47 Datenbank, 45 Marktdaten, 5 Anmeldung; private Matrix nicht aktiviert). Der große ausgewählte PDF-Korpus bleibt 416/497; zusätzliche Steuer-/Zinsbelege stehen daneben, nicht als veränderte Quote desselben Korpus.

Weitere ausgeführte QuoteOracle-Läufe ergaben 5891 EONIA-Kurse (04.01.1999–03.01.2022) und 394 EURIBOR-3M-Kurse (01.02.1994–01.11.2026) aus den gespeicherten öffentlichen ECB-XMLs. Dateien: `.local/oracle/public-ecb-{eonia,euribor3m}.pp.json`. Diese Ausgaben dienen dem getrennten nativen Vergleich im Marktdatenmodul.

Der Sparkassen-Batch ergänzt 27 öffentliche Original-Fixtures des registrierten `SBrokerPDFExtractor`. Der bestehende 416-Fälle-Bestand bleibt regressionsfrei; zusammen sind 443/539 ausgewählte Fälle akzeptiert. Ein falscher Netto-Cent und ein fehlender tatsächlicher Bankabsender werden ausdrücklich abgewiesen.

Benannte Konten-/Depotgruppen mit validierten Gewichten von 1 bis 10000 werden als `ConfigurationSet.client-filter-definitions` gelesen und gespeichert. `reference/portfolio-groups.xml` wurde vom Original-JAR geladen; IDs, Namen und Mitgliedslisten stehen in `portfolio-groups.pp-0.90.0.json`. Ungültig gewichtete, unbekannte, namenlose oder mehrdeutige Konfigurationen bleiben im Rohgraph erhalten und erscheinen nicht als ungewichtete Berechnungsgruppe. 15 native Prüfungen decken Bearbeiten, Hinzufügen, Löschen, Legacy-Hydrierung und Referenzschutz vor SQLite-Commit ab. Unbekannte zusätzliche XML-Felder werden nativ erhalten; der Original-XStream-Loader akzeptiert beliebige zukünftige Felder nicht, weshalb dieser Erhaltungstest getrennt von der Originalreferenz bleibt.

`run-quotes.py --provider EUROSTAT .local/public-eurostat-de.json` führt den Original-Eurostat-Parser aus; Ergebnis `.local/oracle/public-eurostat-de.pp.json`. Für Kurszusammenführung belegt `reference/quote-merge.pp-0.90.0.json` die echte Methode `Security.addAllPrices`: alter Kurs bleibt, Nullkurs und vorheriger letzter Tag werden aktualisiert, zukünftiger Kurs entfällt. Der Runner unterstützt hierfür `--provider SECURITY_MERGE reference/quote-merge.json`.

Abschließender eigener Sparkassen-/Gruppen-Lauf: 870 Prüfungen bestanden (90 Core, 670 XML/Import einschließlich 443 großer Korpusfälle, 49 Datenbank, 56 Marktdaten, 5 Anmeldung; private Matrix nicht aktiviert). Factory-Strukturprüfung und sechs Factory-Tests bestanden. UI-/Release-Nachweise erfolgen separat durch die Integration.

Der direkte kombinierte Live-Oracle `python3 tools/oracle/run-quotes.py --provider ECB_COMBINED_LIVE reference/ecb-combined-request.json` ruft den vollständigen originalen `ECBDataPortalQuoteFeed.getHistoricalQuotes` auf. Ausgeführt: 7.130 Kurse von 1999-01-04 bis 2026-11-05, keine Originalfehler; Rohantworten und URLs sind in `.local/oracle/public-ecb-combined.pp.json` enthalten. Der native Gesamtvergleich wurde inzwischen mit genau diesen beiden gespeicherten Antwortkörpern ausgeführt: alle 7.130 Daten und Kurse stimmen exakt überein. Dieser explizite Live-Modus benötigt Netzwerk, die gespeicherten Einzelserien- und Merge-Modi nicht.

## Integrierter Prüflauf nach Sparkassen- und Gruppen-Batch

`work/native-checkpoint-full.log` bestätigt 952 bestandene Prüfungen: 93 Core, 670 XML/Import, 50 Datenbank, 61 Marktdaten, 7 Anmeldung und 71 private Referenzprüfungen. Die öffentlichen Kursvergleiche prüfen exakt Datum und achtstelligen Kurs: 8.104 Werte aus drei EZB-Einzelreihen, 7.130 Werte der vollständigen originalen €STR/EONIA-Verkettung und 370 deutsche Eurostat-HVPI-Monatswerte. Alle 15.604 Werte stimmen mit den jeweiligen Original-JAR-Ausgaben überein.

`reference/native-public-indices.comparison.json` hält Mengen, Zeiträume, Originalprovenienz sowie Eingabe-/Ausgabe-/Quellhashes und den Protokollhash fest; die Datei enthält keine privaten Portfolioinhalte und keine Rohantworten. Diese Evidenz belegt die konkreten öffentlichen Reihen und geprüften Implementierungen, keine universelle Anbieterparität. Interaktiver OAuth-Login und der separate Release-/UI-Checkpoint bleiben eigenständige Nachweise.

## Aktuelle Kurse und gewichtete Gruppen

`reference/latest-quotes.pp-0.90.0.json` stammt aus ausgeführten Originalmethoden `Security.setLatest`, `getSecurityPrice`, `getPricesIncludingLatest`, `getLatestTwoSecurityPrices` und `ClientFactory.save/load`. Acht Szenarien decken unterschiedliche Vorrangregeln am gleichen Tag, zwischenliegende/zukünftige Kurse, fehlende Historie, Historienupdates und Settergleichheit ab. Die Original-XML enthält eine tatsächlich geteilte Latest-Referenz. `latest-quotes-edited.pp-0.90.0.json` bestätigt anschließend vom nativen Adapter exportierte Werte einschließlich großer unskalierter Volumina.

`LatestQuoteDetails` unterscheidet fehlende Legacy-Metadaten (Objekt nil) von bewusst unbekannten Feldern (Feld nil = PP −1); Null bleibt explizit Null. High/Low verwenden Quote-Skala 10⁸, Volume ist ganzzahlig. Ein geänderter Legacy-Kurs übernimmt keine veralteten OHLC-Felder. Das bisherige `previousClose` wird nicht als aktives Fachfeld modelliert. Native Import-/Export-, Hydrierungs-, Referenz- und Fehlergrenzen sind mit 24 IO-Prüfungen abgedeckt.

Gewichtete Gruppen nutzen PP-Mitgliedslisten `UUID:5000` für 50 Prozent. `weighted-groups-edited.pp-0.90.0.json` belegt originale Lesbarkeit bearbeiteter 25/75- sowie erhaltener 50-Prozent-Konfigurationen; Core-Performance-Goldens bleiben separate Nachweise. `portfolioGroupsMetadataVersion=2` verhindert, dass ältere SQLite-Snapshots bisher ausgelassene Rohgruppen versehentlich löschen. Die Migration ergänzt ausschließlich zuvor ungelesene gewichtete Gruppen; vorhandene bearbeitete Werte bleiben autoritativ. Danach löscht eine explizite leere Liste alle bekannten Gruppen. 14 zusätzliche IO-Prüfungen decken diese Grenzen ab.

Der zugehörige eigene Lauf bestand 924 Prüfungen (108 Core, 706 XML/Import einschließlich 443 PDF-Korpusfällen, 49 Datenbank, 56 Marktdaten, 5 Anmeldung; keine private Matrix). `reference/native-latest-groups.comparison.json` hält Umfang, Hashes und Grenzen fest. Der spätere vollständige App-/Netzwerk-/Private-Checkpoint wird separat protokolliert.

`run-quotes.py --provider COINGECKO reference/coingecko-dates.json` führt die private Originalmethode `CoinGeckoQuoteFeed.fromArray` für fünf Eingabezeilen in vier Zeitzonen aus. `coingecko-dates.pp-0.90.0.json` belegt: UTC 00:00:00 einschließlich Millisekundenanteil gehört zum Vortag; andere Uhrzeiten werden in das lokale Systemdatum umgerechnet. Natives Providerverhalten wird in der Marktdatenintegration dagegen geprüft.

Die Volume-Repräsentation erhält auch negative originale Legacy-Overflowwerte außer dem reservierten −1-Sentinel. Der Fall −2147483648 wurde nativ exportiert und vom Original-JAR wieder gelesen; High/Low behalten ihre separate Validierung.

`run-quotes.py --provider PROVIDER_LATEST reference/latest-provider-fixtures.json` führt zehn Offlinefälle mit 19 Originalkurszeilen aus: Yahoo und Alpha Vantage über unveränderte `getLatestQuote`-Methoden mit ausschließlich ersetztem Netzwerk-Transport (`rpcLatestQuote`), Binance über die private Originalmethode `fromArray`, GenericJSON über `parse`. Die Payloads stehen vollständig im öffentlichen synthetischen Fixture. Belegt sind Börsenzeitzone, GBp→GBP-Ganzzahlkürzung nach Skalierung, GBP→GBX, fehlende gegenüber expliziten null-Feldern, Int64- und alte Int32-Volumina sowie unterschiedliche Volume-Behandlung für JSON-Strings und -Zahlen. Kraken besitzt keinen separaten Parser-Einstieg; dieser Batch behauptet deshalb keinen vollständigen Offline-Originalvergleich des Kraken-Parsers.

Abschließender eigener Lauf nach Signed-Volume-Erweiterung: 963 Prüfungen bestanden (Kern 110, XML 708, Datenbank 49, Kurse 91, Anmeldung 5, private Referenz 0). Die Quellen und Original-Goldens des IO-Batches sind im Vergleichsbericht gehasht; sechs Factory-Tests und die Factory-Strukturprüfung bestanden ebenfalls.

## Native Online-Wertpapiersuche

`SecuritySearch.swift` implementiert öffentliche Yahoo-Symbolsuche und Portfolio-Performance-Suche. Reine Parser vergleichen neun Treffer aus drei synthetischen Antwortformaten mit den tatsächlichen Originalmethoden `YahooSearchProvider.extractFrom`, `YahooSymbolSearch.Result.from` und `PortfolioPerformanceSearchProvider.Result.from`; der Oracle läuft mit deutscher Locale. Regeneration: `python3 tools/oracle/run-quotes.py --provider SECURITY_SEARCH reference/security-search-fixtures.json`.

18 eigene Offlineprüfungen bestanden, einschließlich Feldpriorität, Börsenplatzsortierung, Feed-ID/URL/Properties, fehlender Währung, Dubletten, Antwortgrößen, ungültiger Suchtexte und expliziter Ablehnung unbekannter Anbieter. Der eigenständige native Live-Lauf bestand 20 Prüfungen: Yahoo lieferte sieben Listings für AAPL; der öffentliche PP-Endpunkt lieferte 241 Listings für Apple. Keine Anmeldung, Tokens oder Portfolioinhalte wurden gesendet. Diese veränderlichen Live-Metadaten liegen ausschließlich unter `.local/oracle/security-search-live-*.json`; `reference/native-security-search.comparison.json` enthält Mengen, fehlende Währungsfelder, Provenienz und Hashes.

Die native Yahoo-Netzwerksuche verwendet vorerst nur `/v1/finance/search`; die zusätzliche Aggregation mit dem PP-Yahoo-Lookup-Endpunkt bleibt offen. Sechs weitere in PP registrierte Suchprovider sind noch nicht implementiert. PortfolioReport ist in diesem Originalstand kein registrierter Suchprovider mehr. Ergebnisse werden pro Börsenplatz angeboten und enthalten die tatsächliche spätere Kursfeed-ID; fehlende Währung wird nicht aus einem Ticker geraten. Das Anlegen eines Wertpapiers und die UI-Auswahl sind separate Integrationsschritte. Der native Gesamtprüfläufer ist angebunden; dieser Batch wurde wegen unabhängiger Datenbankarbeiten zusätzlich isoliert ausgeführt.

Die Portierung der Such-Feldregeln und Typenbezeichnungen verweist im Swift-Modul auf PP 0.90.0 und trägt EPL-1.0; die Suchantwort-Fixtures sind eigenständig synthetisch.

## Integrationsprüfung vom 6. November 2026

Der Root-Gesamtlauf in `work/native-checkpoint-latest-full.log` bestand 1098 Prüfungen: 119 Core, 708 XML/Import einschließlich 443 akzeptierter großer PDF-Korpusfälle, 60 Datenbank, 133 Marktdaten einschließlich Suche, sieben lokale Anmelde-Protokollprüfungen und 71 private Originalreferenzen. Die drei öffentlichen ECB-Reihen (8104 Werte), die kombinierte €STR/EONIA-Reihe (7130 Werte) und Eurostat (370 Werte) stimmen weiterhin in sämtlichen 15.604 geprüften Kurswerten mit dem Original überein. Diese Zählung bezeichnet diesen konkreten Integrationsstand; Release, Signatur und UI-Prüfung werden im Checkpoint separat protokolliert.

Native Latest-Netzwerkabrufe für Yahoo, PP (AMZN), CoinGecko, EOD, Twelve Data mit öffentlichem Demo-Schlüssel und MFAPI waren erfolgreich; Logs liegen unter `work/live-latest-*.log`. Binance lieferte nach dem lokalen Tageswechsel keine abgeschlossene aktuelle Zeile und wurde korrekt als nicht verfügbar (`nil`) behandelt. Das ist kein erfolgreicher Binance-Latest-Kursnachweis. Die Live-Abrufe belegen Transport und Parsing; die unabhängigen Originalvergleiche bleiben auf die ausdrücklich dokumentierten synthetischen Providerfälle beschränkt. Tatsächliche interaktive OAuth-Anmeldung bleibt ungeprüft.

## Commerzbank-Einzelabrechnungen

Der neue native Adapter wurde mit 30 unveränderten öffentlichen Commerzbank-Belegen gegen `CommerzbankPDFExtractor` aus dem installierten Original-JAR geprüft: 20 Käufe/Verkäufe/Dividenden sowie zehn separate Steuern/Erstattungen. `reference/commerzbank.pp-0.90.0.json` enthält Originalbeträge, Mengen, Währungen, Datumswerte und vollständige Units samt Provenienz. Fünf weitere Originalausgaben und Texte liegen unter `reference/import-rejections/`; drei fachlich nicht vollständig aufgelöste Abrechnungen und zwei vom Original als unnötig markierte Nullsteuerfälle bleiben gesperrt. Vorsteuerabrechnungen und separate Steuerbuchungen warnen ausdrücklich vor unvollständiger oder doppelter Übernahme. An diesem historischen Einzelimportstand waren kombinierte Dokumente noch gesperrt; der aktuelle Mehrdateivertrag steht oben.

Der große Korpus besteht nun mit 463/562 ausgewählten Fällen; sämtliche bisherigen 443 akzeptierten Dateien bleiben erhalten, keine Mismatches. Die kleine öffentliche Regression umfasst 144 Banktexte plus drei synthetische Flex-Statements. 13 zusätzliche Grenzprüfungen decken Ablehnungen, Absender, Netto-Cent, Vorsteuerwarnung und vorhandene Wertpapierkennungen ab. Der SecurityCache-Quellvertrag wird nativ als ISIN-/Tickerpräfix-/WKN-Fallback mit Mehrdeutigkeitsprüfung umgesetzt; bestehende Metadaten werden dabei nicht ergänzt.

Ausgeführter eigener Integrationslauf: 1129 Prüfungen (126 Core, 791 XML/Import einschließlich großem PDF-Korpus, 59 Datenbank, 148 Marktdaten, fünf Anmeldeprüfungen; private Matrix nicht aktiviert). Log `.local/native-commerzbank-check.log`. Release/Signatur/UI und private Referenz werden im nachfolgenden Root-Checkpoint getrennt geprüft.

## Historischer Stand f72c2ac

Der vorangehende native Release `20261106T012909Z-33c1fd6d` bestand 3480 Prüfungen in Debug und Release (867 Core, 1136 IO, 77 SQLite, 1322 Marktdaten, 7 Anmeldung, 71 private Vergleiche), 181 Ansichtsprüfungen und 18 Factorytests. Der damals akzeptierte Bankkorpus umfasste 542/594 Fälle. Der Stand enthielt Konto-/Depotdetails, begrenzte JSON-Arraybereiche und Indexlisten sowie zusätzliche Postbank-Basisbelege. Spätere Depotdetail-, HTML- und Ertragsnachweise gehören zu ihren eigenen Ausführungszeitpunkten.

## Historischer Stand ed58925

Release `20261106T015837Z-0b9ff562`: 3639 native Prüfungen in Debug und Release, 207 Ansichtsprüfungen, 18 Factorytests; PDF547/594. Dieser Stand führte originale HTML-Tabellenregeln, korrigierte Depotdetails, kontextbezogene Importe und zusätzliche Postbank-Erträge zusammen. Der danach vollständig geprüfte Zwischenstand mit3797/216/19 wurde wegen neu entdeckter Diagrammabweichungen nicht verpackt. Nettozins- und Starttagkorrekturen wurden anschließend separat originalverglichen und in einem neuen Gesamtprüflauf gesichert.


## Historischer Stand c814c38

Release `20261106T025052Z-cfb714a1`: 3817 native Prüfungen in Debug und Release (930 Core, 1199 IO, 77 SQLite, 1533 Marktdaten, sieben Anmeldung, 71 private Vergleiche), 600 Ansichtsprüfungen und 19 Factorytests. Der Korpus enthielt 549 finanzielle Matches plus einen expliziten Skip bei 594 Belegen. Variable Kurs-URLs, generische Abrufzyklen und die originalverglichenen Nettozins-/Starttagkorrekturen waren enthalten. Der folgende Erweiterungslauf wurde vor der Verpackung wegen einer Eurostat-Regression abgebrochen; erst nach getrennter Anbieterbehandlung wurde ein neuer vollständiger Checkpoint erstellt.

## Historischer Stand 7d2cc80

Release `20261106T034330Z-4b18d291`: 4071 native Prüfungen in Debug und Release (930 Core, 1285 IO, 77 SQLite, 1701 Marktdaten, sieben Anmeldung, 71 private Vergleiche), 620 Ansichtsprüfungen und 19 Factorytests. Der Korpus enthielt 579 finanzielle Matches plus einen Skip bei 741 Belegen. Enthalten waren Flatex-EUR-Einzelbelege, begrenzte generische JSON-Filter und Zahlenwerte sowie die Auswahl der 19 Client-Diagrammreihen. Der vorherige Eurostat-Fehler wurde durch getrennte Anbieterregeln behoben, bevor dieser Stand verpackt wurde.

## Historischer Stand 777d83f

Release `20261106T042547Z-b1ce900b`: 4200 native Prüfungen in Debug und Release (938 Core, 1370 IO, 77 SQLite, 1737 Marktdaten, sieben Anmeldung, 71 private Vergleiche), 638 Ansichtsprüfungen und 19 Factorytests. Der Korpus umfasste 588 finanzielle Matches plus einen Skip bei 741 Belegen. Typisierte Diagrammprofile, Flatex-USD/EUR-Einzelbelege, Unicode-Filter und die Zinsgebührenkorrektur wurden integriert. Der private XML-SQLite-XML-Originalrundlauf war erneut bytegleich und in allen sieben Vergleichsbereichen identisch.

## Historischer Stand 4f2de53

Release `20261106T045953Z-713aab62`: 4597 native Prüfungen in Debug und Release (1286 Core, 1419 IO, 77 SQLite, 1737 Marktdaten, sieben Anmeldung, 71 private Vergleiche), 744 Headless-Ansichts-/Anwendungsprüfungen und 19 Factorytests. PDF588 plus ein Skip bei741. Enthalten waren die originale Kreuzwährungsrundung, explizite USD/EUR-CSV-Käufe, Profilstile und der erste tatsächliche AppModel-/SQLite-Importnachweis.

## Historischer Stand da073ed

Release `20261106T053920Z-bdc27e20`: 4998 native Prüfungen in Debug und Release (1286 Core, 1820 IO, 77 SQLite, 1737 Marktdaten, sieben Anmeldung, 71 private Vergleiche), 847 Headless-Ansichts-/Anwendungsprüfungen und 19 Factorytests. PDF: 596 finanzielle Matches plus ein reiner Skip bei 749 Fällen. Enthalten waren erweiterte CSV-FX-Modi, N26, zusätzliche IB-Flex-Anlageklassen, Jahres-Heatmap und echte AppModel-Importprüfungen.

## Historischer Stand 7e5cfd0

Release `20261106T062237Z-77675ce7`: 5276 native Prüfungen in Debug und Release (1321 Core, 2063 IO, 77 SQLite, 1737 Marktdaten, sieben Anmeldung, 71 private Originalvergleiche), 1167 Headless-Prüfungen und 19 Factorytests. PDF: 632 finanzielle Matches und sechs reine Skip-Belege aus 799 Varianten. CSV-Konto-/Depotüberträge, Monats-Heatmap, Zahlungsgrenzen und Deutsche Bank im dokumentierten Umfang integriert. Der nachfolgende sichtbare Smoke-Test bezog sich auf genau dieses App-Paket.
