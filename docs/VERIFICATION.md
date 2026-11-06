# Unabhängige Prüfung der nativen Anwendung

Die App besteht aus Swift/SwiftUI und SQLite. Die Entwicklungs-Oracle lädt das Original-JAR von **Portfolio Performance 0.90.0**, Quellcommit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Java, ECJ und Python werden nicht mit der App ausgeliefert. Der frühere Webprototyp und seine TypeScript-Tests belegen keine native Parität.

## Geltungsbereich und aktueller Stand

Der zuletzt verpackte native Prüfstand besteht **3639 Prüfungen** (910 Core, 1163 XML/Import, 77 Datenbank, 1411 Marktdaten, sieben Anmeldung, 71 private Originalvergleiche), jeweils im Debug- und optimierten Release-Modus, sowie **207 Headless-UI-Prüfungen** und **18 Factorytests**. Die zweimalige Ausführung zählt nicht als doppelte Testabdeckung. Der komplette Ablauf wird mit `python3 tools/release-native.py --with-optional-checks` ausgeführt; Release-Build, Signatur, tatsächliche Zähler, Quell-/Binärhashes und Protokollhashes stehen in `reference/native-checkpoint.json`. Die Bildschirmprüfung und die tatsächliche interaktive PP-ID-Anmeldung bleiben offen.

Dieser Lauf enthält die private XML-/EZB-Matrix, sämtliche 15.604 öffentlichen Indexwerte, 39 AMFI-NAV-Stichproben, 93 öffentliche DivvyDiary-Ereignisse, 200 öffentliche Suchtreffer und **547 von 594** ausgewählten öffentlichen Bankbelegen. Keine Regressionen oder Abweichungen bei akzeptierten Belegen. `reference/native-comdirect-trades.comparison.json` dokumentiert acht weitere Handelsvarianten.

Sechs zusätzliche S-Broker-Belege und vier Comdirect-FX-/Steuerfälle samt Fehlergrenzen sind in `native-sbroker-fx.comparison.json` und `native-comdirect-fx.comparison.json` mit Quell-/Protokollhashes dokumentiert. Die Factory-Aufgaben unterscheiden begrenzte native Basisnachweise und konkrete offene Erweiterungen; erledigte Aufgaben benötigen eine bestandene native Vergleichsevidenz.

Im integrierten Prüfstand sind auch die folgenden Erweiterungen enthalten: Zwei EUR-/USD-Kupongutschriften und drei Postbank-Erträge mit jeweils zwei ausgewiesenen Steueranteilen sind zusätzlich originalverglichen. Alle 32 Postbank-Belege bleiben inventarisiert: **25/32** akzeptiert, sieben konkret abgewiesen. Der Gesamtkorpus liegt bei **547/594** ohne Abweichung oder Regression gegenüber den bisherigen 542 Fällen. `native-postbank-income.comparison.json` dokumentiert die fünf Fälle und 17 neue Fehlergrenzen (insgesamt 45 Postbank-Grenzprüfungen). Kauf05, Dividende04, Storno, Vorabpauschalen und Kontoauszüge bleiben geschützt.

Prüfzahlen sind keine Vollständigkeitsbehauptung. Die Factory führt 142 originale PDF-Adapter; zehn Bankfamilien sind teilweise implementiert. Der maschinenlesbare Korpus enthält auch jede nicht unterstützte Variante mit Fehlergrund. Details zu CSV, Flex und PDF stehen in `IMPORT_GAPS.md`. Frühere Laufzahlen und damalige Grenzen sind ausschließlich in `VERIFICATION-HISTORY.md` archiviert.

## Reproduzierbare native Prüfung

```sh
python3 tools/release-native.py
python3 tools/check-native.py
PP_CHECK_MODULES=io PP_PDF_CORPUS=1 python3 tools/check-native.py
python3 tools/factory.py check
python3 -m unittest discover -s factory -p 'test*.py'
```

`PortfolioChecks` benötigt keine XCTest-Laufzeit. Die Modulauswahl wird ausdrücklich ausgegeben; nicht gewählte Bereiche zählen null. Der große PDF-Lauf benötigt die gepinnte Originalquelle unter `work/pp-0.90.0` und `.local/oracle/native-pdf-corpus-values.json`. Nach Einrichtung der Original-Oracle regeneriert `python3 tools/oracle/regenerate-corpus.py` diese Werte. Der Test schützt jede zuvor akzeptierte Datei einzeln, nicht nur eine Mindestanzahl.

Geld, Anteile und Kurswerte werden dezimal beziehungsweise skaliert exakt verglichen. IRR/TWR-Vergleiche verwenden die jeweils im Check angegebene numerische Toleranz. Relevant sind Geschäftsgrößen und unabhängig erzeugte Referenzen; derselbe native Rechenweg gilt nicht als unabhängiger Erwartungswert.

## Original-Oracle und Herkunft

Die Python-Runner unter `tools/oracle/` verwenden das installierte PP-0.90.0-JAR und den fest gehashten ECJ-Compiler. `run.py` vergleicht Portfolio-Snapshots/Performance, `run-pdf.py` originale Bankparser, `run-quotes.py` originale Quote-/Suchparser. Eingaben, JAR, Harness, Compiler und Ausführungszeit sind in den jeweiligen Berichten aufgezeichnet.

```sh
python3 tools/oracle/run.py reference/synthetic.xml 2025-06-30 2024-12-31
python3 tools/oracle/run-pdf.py comdirect reference/importers/comdirect-Dividende11.txt
python3 tools/oracle/run-pdf.py comdirect --combine reference/importers/comdirect-Dividende11.txt reference/importers/comdirect-SteuerbehandlungVonDividende11.txt
python3 tools/oracle/regenerate-comdirect-batches.py
python3 tools/oracle/run-quotes.py --provider PROVIDER_LATEST reference/latest-provider-fixtures.json
```

Echte XMLs, SQLite-Dateien und private Originalausgaben bleiben unter `.local`. Das ausgeschlossene frühere verschlüsselte Portfolio wird nicht verwendet. Öffentliche Banktexte stammen aus dem gepinnten PP-Testbestand; Lizenz/Herkunft stehen in `reference/importers/NOTICE.md`. Synthetische Referenzen sind ausdrücklich getrennt.

## Finanzmodell und XML

`CoreChecks`, `IOChecks` und die optionalen privaten Prüfungen vergleichen die gespeicherten Originalgoldens unter `reference/`: Konten/Positionen, FIFO und gleitender Durchschnitt, IRR/TWR/Risiko, Wertpapierbeiträge, Gruppen, gewichtete Gegenbuchungen, Benchmarks, Zahlungsansichten, Kalender und begrenzte Rebalancing-Fälle. Jede spezielle Referenz trägt ihren eigenen Geltungsbereich. Erweiterungen gegenüber Originalfehlern, etwa bestimmte Trade-Richtungswechsel, sind keine behauptete PP-Parität.

XML-Prüfungen decken Referenzgraphen, unbekannte Metadaten, Kommentare/Verarbeitungsanweisungen, Legacy-Hydrierung, neue Gegenbuchungen, Ereignisse, Feed-Eigenschaften, Attribute und Gruppen ab. Änderungen werden erneut eingelesen und mit dem Modell verglichen. Nicht auflösbare Referenzen oder verlustbehaftete Transformationen brechen ab. `native-compressed-roundtrip.comparison.json` belegt zusätzlich den autorisierten Beispielrundlauf XML → LZFSE-SQLite → XML → Original-JAR: sieben Vergleichsbereiche exakt identisch; private Inhalte sind nicht Teil des Berichts.

Nach der Ex-Datum-Erweiterung wurde die autorisierte Beispieldatei erneut vollständig in eine neue native SQLite-Testdatenbank importiert, nativ exportiert und im Original-JAR geladen. Sieben Vergleichsbereiche stimmen exakt überein; die Exportdatei ist bytegleich mit der unveränderten Eingabe. Der neue Ausführungszeitpunkt, Eingabe-/Export-/Oraclehashes und Quellstand stehen unter `dividendPrivateRoundtripEvidence` im aktuellen Checkpoint. Die aktive App-Datenbank wurde nicht verändert.

Latest-Goldens unterscheiden historische Bewertung, Preise einschließlich Latest und die letzten zwei Preise. High/Low behalten acht Dezimalstellen; Volume bleibt ein vorzeichenbehafteter Ganzzahlwert mit −1 als unbekannt. Legacy-Details werden nur ergänzt, wenn der zugehörige Kurs noch unverändert ist. Die Referenzen `latest-quotes*` und `latest-provider-fixtures*` belegen die beschriebenen Fälle, keine universelle Anbieterparität.

## Einzelbelege und Mehrdateiimporte

Die kleine öffentliche Regression enthält 251 Banktexte und drei synthetische Flex-Statements. Beim großen Korpus werden Buchungsanzahl, Art, Datum, Betrag, Währungen, Mengen, Wertpapierkennung sowie sämtliche Gebühren-, Steuer- und FX-Unit-Felder verglichen. 547/594 akzeptierte Fälle verteilen sich auf TR 79/87, Scalable 41/41, Baader 89/94, ING 56/57, DKB 40/43, Comdirect 89/96, Consors 75/79, S Broker/Sparkasse 33/42, Commerzbank 20/23 und Postbank 25/32. Zusätzliche Steuer- und Zinsbelege außerhalb dieser Auswahl werden separat geprüft.

Commerzbank: 30 Einzelbelege und fünf Original-Mehrdateiszenarien; 21 native Batchprüfungen sichern passende Steuerpaare, Ausschluss, Wiederwahl und Herkunft. Comdirect: 79 Einzelbelege und 19 Original-Mehrdateiszenarien; 61 native Batch-/Grenzprüfungen. Bei jeder Auswahl wird aus unveränderten Einzelvorschauen neu aufgebaut. Ein zusammengeführter Beleg behält beide Datei-IDs. Bankzugehörigkeit, Wertpapier und Kalendertag müssen passen.

Comdirect speichert ursprüngliche Brutto-Units **vor** der Einzel-Nachbearbeitung gesondert. Sonst würde eine später ausgewählte Steuerdatei bereits korrigierte Units erneut korrigieren. Der Originalfall Dividende14 belegt die Unterschiede 13,70/13,69 vor gemeinsamer gegenüber 13,69/13,69 nach isolierter Verarbeitung. Die sichtbare Einzelvorschau bleibt unverändert.

Die Original-Wertpapierwährung kann von der Lesereihenfolge abhängen: Eine zuerst gelesene Steuerdatei legt ein neues Wertpapier gegebenenfalls in Kontowährung an. Diese Reihenfolgevarianten sind ausdrücklich originalverglichen. Mehrdeutige Paare und automatische Steuererstattungsverrechnung blockieren nativ, obwohl PP bei Duplikaten teilweise nur den ersten Beleg korrigiert. Nullsteuer-Korrekturbelege, beliebige zusammengesetzte Einzel-PDFs und ungeprüfte FX-Rekonstruktionen bleiben gesperrt. `reference/import-rejections/` enthält 22 öffentliche Gegenbeispiele mit gesonderter Ablehnungsbedeutung.

`native-security-events.comparison.json` ergänzt fünf native NOTE-/XML-Prüfungen und zwei Original-Goldens: eigene Notizen bearbeiten, ergänzen und löschen; Split-/Dividendenfelder bleiben erhalten. Das nativ exportierte Dokument wurde erneut im Original geladen; alle vier Ereigniszeilen stimmen überein. Unbekannte Event-Kinder bleiben beim Bearbeiten erhalten, das Löschen referenzierter Ereignisse wird abgewiesen.

`native-dividend-metadata.comparison.json` ergänzt 17 Ereignis-/Metadatenprüfungen insgesamt. Fehlende Ex-/Zahltage werden ohne leere XML-Datumselemente geschrieben. Sechs native Ereignisse und zwei vorhandene Buchungs-Ex-Daten sind im Original geladen, gespeichert und erneut geladen worden. Account-exDate bleibt auch außerhalb von DIVIDENDS erhalten. Eine versionierte Legacy-Hydrierung ergänzt zuvor ungelesene Felder, ohne bewusste Löschungen, Notizen oder Finanzdaten zu überschreiben.

## Kurse, Suche, Anmeldung und UI

`native-public-indices.comparison.json` belegt sämtliche 15.604 verglichenen ECB-/Combined-/Eurostat-Werte. `latest-provider-fixtures.pp-0.90.0.json` und `coingecko-dates.pp-0.90.0.json` enthalten 19 Latest-Zeilen beziehungsweise 20 Zeitzonenfälle. `native-additional-public-feeds.comparison.json` dokumentiert acht Bitfinex/MEXC-Originalzeilen und 39 AMFI-NAV-Stichproben. `native-cs-sifting.comparison.json` ergänzt acht originale CS-/Sifting-Kurse innerhalb von 29 Anbieterprüfungen, einschließlich Sifting-Fensterabfragen und Fehlerpfaden. Der öffentliche CS-Abruf scheiterte an DNS-Auflösung; Sifting wurde ohne echten Zugangsschlüssel nur mit simuliertem Transport geprüft. Erfolgreiche Liveabrufe belegen Netzwerk und Parsing; sie sind kein automatischer Original-Preisvergleich.

`native-finnhub-quandl.comparison.json` ergänzt 13 Originalkurse in elf Fällen und 47 native Prüfungen. Im isolierten JVM-Classpath ersetzt ein Transportfixture ausschließlich `WebAccess`; Provider- und Rechenbytecode stammen aus dem gepinnten JAR. Fehler-/Paging-/Schlüsselgrenzen sind offline geprüft, echte authentifizierte Finnhub-/Nasdaq-Data-Link-Abrufe ohne Zugangsschlüssel bleiben ungeprüft. Der Nachweis dokumentiert bewusste Unterschiede bei Hosts, Zeitgrenzen und Fehlerbehandlung.

`native-dividend-provider.comparison.json` belegt 51 neue Offlineproviderprüfungen und 93 öffentliche AAPL-Dividendenereignisse gegen den unveränderten Originalparser (94 optionale Prüfungen). Der öffentliche DivvyDiary-Endpunkt lieferte ohne Key HTTP200; ein authentifizierter Login ist nicht belegt. `native-dividend.comparison.json` ergänzt acht Ex-Datum-Matching- und fünf Ereignisabgleich-Fälle. Originalduplikatfälle werden zum Schutz bestehender Metadaten ausdrücklich abgewiesen. Der App-Workflow prüft XML-Kompatibilität sowie Projekt/Revisionsstand vor der einzelnen Speicherung; Headless-UI-Prüfungen ersetzen weiterhin keine sichtbare Bedienabnahme.

`native-security-search.comparison.json` belegt neun Original-Metadatentreffer, 18 Offlineprüfungen und öffentliche Yahoo-/PP-Livesuchen. `native-additional-search.comparison.json` ergänzt TwelveData, Finnhub, EODHD, Leeway, CoinGecko und DivvyDiary: 77 Originalfälle mit 83 synthetischen Treffern, 304 neue Offlineassertions sowie 175 öffentliche Treffer mit 353 optionalen Assertions. Die gezielte Marktsuite besteht 977 Prüfungen. Native HTTP-Suchen liefern 30 TwelveData-Treffer mit öffentlichem Demo-Schlüssel und 144 CoinGecko-Treffer ohne Schlüssel. Alle acht registrierten Suchanbieter haben damit native Behandlung; die Ergebnisse enthalten geprüfte Feed-Konfigurationen. Es werden keine Portfolioinhalte übertragen.

Der Originalvergleich fand und korrigierte die Behandlung der leeren CoinGecko-Suchanfrage im Katalogcache. Fehlende Finnhub-/CoinGecko-Währungen werden ausdrücklich gewählt; Leeway-Börsenplätze werden flach dargestellt. Solche dokumentierten Unterschiede sind keine behauptete Parität. Weitere Konfigurationen, persönliche authentifizierte Zugänge und sichtbare Keychain-/Suchabläufe bleiben offen. Die gezielte Suchsuite und die öffentliche Antwortmatrix sind zusätzlich im vollständigen Debug-/Release-Lauf enthalten.

Lokale OAuth-Protokolltests prüfen State, Loopback, Abbruch, Refresh/Rotation und Rennen beim Logout mit simuliertem Tokenaustausch. Die tatsächliche Browser-/Keychain-/Identitätsanbieter-Anmeldung ist damit nicht belegt. Headless-UI-Prüfungen sichern Ansichts- und Editorlogik; eine wegen gesperrter macOS-Sitzung nicht ausgeführte Bildschirmprüfung wird nicht ersetzt. Release, Signatur, Verpackung und private Gesamtmatrix bleiben Teil des getrennten Root-Checkpoints.


`native-leeway-cache.comparison.json` ergänzt drei Leeway-Originalkurse und 31 zusätzliche Parser-/Transport-/Cacheprüfungen. Sifting und Leeway teilen vollständige Antworten für Historie und aktuelle Kurse innerhalb von fünf Minuten; frühere Datumsanforderungen, geänderte Zugangsdaten und Konfigurationen lösen eigene Abfragen aus. Leeway wurde ohne echten API-Schlüssel nur gegen das Original und simulierten Transport geprüft.

`investment-plan-precision.pp-0.90.0.json` belegt sechs Originalfälle der skalierten Double-Rundung bei Sparplanstückzahlen. `quote-quality.pp-0.90.0.json` belegt fünf Kursqualitätsfälle; die native Detailansicht zeigt Handelskalender, erwartete Kurse und Fehlintervalle. Gespeicherte PP-Diagrammprofile sind typabhängig auswählbar, ohne ihre Serien und Stile umzuschreiben.

Die allgemeine Rebalancing-Berechnung portiert die originale Commons-Math-SVD und das Fixed-Sum-Verfahren. `native-general-rebalancing.comparison.json` belegt elf SVD-Matrizen, acht Fixed-Sum-Matrizen, 505 Gewichtungsfälle und weitere Taxonomievarianten. Originale Hash-Reihenfolgen können mehrdeutige oder ungenaue Vorschläge um einen Cent verändern; native deterministische Ergebnisse zeigen diese Grenze und abweichende gerundete Summen sichtbar. Ausgeschlossene übergeordnete Anlagen werden gezielt abgewiesen. Grenzen: 128 Variablen, 512 Gleichungen, endliche Zahlen und begrenzte Iterationen; Simulation für das Gesamtportfolio, keine automatische Handelsbuchung. Die einfache Berechnung bleibt zusätzlich wählbar. Die übersetzte SVD steht unter Apache 2.0; zugehörige LICENSE-/NOTICE-Dateien liegen unter `native/ThirdParty` und im App-Bundle.

Das Buchungsjournal unterstützt Suche, Filter, sichtbare Mehrfachauswahl und CSV-Export in Tabellenreihenfolge. Sammellöschungen prüfen Projektidentität und Revision, entfernen Gegenbuchungen zusammen und speichern einen gemeinsamen Rückgängig-Schritt. Acht Datenbankprüfungen sichern atomare Ablehnung ungültiger Auswahlen, Planreferenzen, Revision, Undo und Redo. Diese Nachweise ersetzen keine grafische Bedienprüfung.

`native-dashboard-reorder.comparison.json` ergänzt 13 XML-Prüfungen für eingefügte und importierte Spalten/Widgets, spaltenübergreifendes Verschieben und gleich aussehende Widgets mit unterschiedlicher XML-Identität. Neue Elemente haben keinen Quellpfad; nur eindeutige Originalpfade dürfen Knoten wiederverwenden. Unbekannte Metadaten und Links bleiben am Originalknoten. PP 0.90.0 lädt das separate schema-gültige Exportbeispiel mit drei Spalten und fünf Widgets. Absichtlich unbekannte Zukunftsfelder gehören ausschließlich zur nativen Erhaltungsprüfung und werden vom Original selbst abgewiesen.

`native-yahoo-aggregation.comparison.json` belegt zusätzlich 13 Originalfälle mit 57 synthetischen Treffern und 130 Offlineassertions sowie 25 öffentliche AAPL-Treffer mit acht weiteren Assertions. Die native HTTP-Suche liefert 25 Treffer. Ein öffentlicher Originalname fehlt und wird nativ als Ticker angezeigt; Teilerfolg mit sichtbaren Endpunktwarnungen und weitere Schutzunterschiede sind ausdrücklich qualifiziert. Daraus folgt keine allgemeine Suchparität.

Die Depotdetailansicht verwendet einen **materialisierten PP-Depotfilter** und berechnet die Vermögensansicht anschließend ohne erneuten Filter. Ein bloßer Filter auf dem vollständigen Dokument und pauschal übernommene interne Lotkosten bilden diese Ansicht nicht nach. `native-transfer-in-before-out.comparison.json` dokumentiert acht Originalfälle (Quell-/Zieldepot, vor/nach Ausgang, EUR/USD→EUR) mit jeweils FIFO und gleitendem Durchschnitt. Alle **8 × 2 Kombinationen** prüfen Wert, Einstand und Gewinn in Berichtswährung. Vor dem Ausgang beträgt der Zieleinstand in diesen gefilterten Originalfällen null; nach dem Ausgang ergibt sich für die USD-Quellposition FIFO 416,66 EUR gegenüber Durchschnitt 416,67 EUR. Die interne Lotaufteilung 416,66/416,67 EUR ist ein gesonderter Befund und kein allgemeiner Anzeigevertrag. Bei Nullbasis bleibt der native Gewinnprozentsatz leer (`nil`), während PP Unendlich ausgibt; diese bewusste Abweichung ist keine Prozentparität. Fehlende historische Wechselkurse bleiben ausdrücklich offen.

`native-transfer-in-before-out.comparison.json` belegt vorgezogene FIFO-Losüberträge in klar abgegrenzten gleich- und mehrtägigen Fällen, auch mit zwischenzeitlichem Kauf oder Verkauf. Die Depotkosten in USD und EUR werden direkt aus dem Original ausgelesen. Stichtage vor dem späteren Ausgang sind für FIFO im Gesamtmandanten und für die geprüften 100-/50-Prozent-Gruppen originalverglichen. Im Gesamtmandanten werden Lose bereits übertragen, Stückbestände getrennt nach Datum geführt und beide Positionen gewarnt. Der Gruppenfilter rekonstruiert die Seiten auf dem Ausgangsdatum; dort bleibt vor diesem Datum nur die Quellposition. Die materialisierten Einzeldepotansichten sind für beide Kostenmethoden in der oben beschriebenen 8×2-Matrix belegt. Andere Filter-/Gewichtungskonstellationen und ungefilterte native Depotzeilen sind keine separat belegte PP-Vermögensübersicht.

Nach der Dashboard-Exportänderung wurde der vollständige private XML → SQLite → XML → Original-JAR-Rundlauf erneut ausgeführt. Wieder stimmen alle sieben Vergleichsbereiche exakt überein; der Export ist bytegleich und die Quelldatei unverändert. `dashboardPrivateRoundtripEvidence` im Checkpoint enthält die neuen Ausführungs- und Prüfsummenbelege.

`native-json-array-selectors.comparison.json` belegt 38 Originalfälle, darunter 21 unterstützte nichtleere Fälle mit 86 Rohkurszeilen, und 69 zusätzliche native Prüfungen. Die begrenzte JSONPath-Auswertung unterstützt Arraybereiche und Indexlisten einschließlich geprüfter negativer Grenzen. Das Original ignoriert die Schrittangabe in `[1:4:2]`; nativ wird dieses Format ausdrücklich abgewiesen. Größen-/Tiefengrenzen und Abbruch sind geprüft; Filter, Rekursion, Schlüsselunion und Funktionen bleiben offen. Dies ist ein lokaler Parsernachweis ohne Live- oder UI-Paritätsbehauptung.

Die Konto- und Depotdetails öffnen über Liste und Suche. Kontozeitreihen bleiben in Kontowährung, Depotwerte schließen das separat angezeigte Verrechnungskonto aus. Headless-Fälle prüfen Datumfilter, native/umgerechnete Werte, fehlendes FX, entfernte Ziel-IDs und die gefilterten Depotmetriken. Der integrierte Headless-Prüfstand ersetzt keine sichtbare Fensterprüfung.

Die Postbank-Kupons werden wie im Original als `DIVIDENDS` mit durch 100 geteilter Nominale gebucht. Dividende13 verwendet den 25. Januar als Gutschrift-Valuta, nicht den 23. Januar als Zahlbarkeitstag. Fremdwährungssteuerzeilen werden gegen die Kontowährungsbeträge geprüft; originale TAX-Units enthalten hier ausschließlich Kontowährung. Die Gemeinschaftskontogruppe ist ausdrücklich auf zwei eindeutige 50-Prozent-Anteile mit jeweils einer KapSt-/Soli-Zeile begrenzt. Andere Aufteilungen und zusätzliche Steuerarten bleiben offen.

`native-html-table.comparison.json` belegt 41 Originalfälle mit 46 Originalkurszeilen und 89 zusätzliche native Prüfungen. Drei HTML-Dateien stammen unverändert aus den öffentlichen PP-Tests (Herkunft/Lizenz in `reference/HTML-NOTICE.md`). Sprachabhängige Zahlen, wissenschaftliche Exponenten, Spaltenüberschriften, Datum/Zeit, die erste erkannte Tabelle und die originale Auswahl eines Intraday-Kurses sind begrenzt verglichen. Das Original normalisiert unmögliche Kalenderdaten; nativ werden sie bewusst mit Warnung ausgelassen. Die Grenzen für Dokumente, Tabellen, Zeilen und Spalten sowie Abbruch gelten auch bei benutzerdefinierten Spalten. Native Rückgaben sind chronologisch sortiert. Variable URLs, weitere HTML-Varianten und Live-Seiten sind damit nicht vollständig belegt.

CSV-/PDF-Importe lassen sich aus Konto- und Depotdetails mit ID-basierter Vorauswahl öffnen. Die Form prüft ihre ursprüngliche Projektidentität vor und nach der Dateiauswahl sowie vor der Analyse. Gleichnamige Ziele erhalten stabile eindeutige Zusätze; typisierte Vorschauauflösung verhindert falsche Namen bei gleichen IDs unterschiedlicher Objektarten. Vier zusätzliche Ansichtsprüfungen sichern die Anzeigekollisionen; die vollständige Ansichtsuite umfasst 207 Prüfungen.
