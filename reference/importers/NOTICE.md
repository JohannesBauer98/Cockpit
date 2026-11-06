# Herkunft und Geltungsbereich

CSV ist eine eigenständige Swift-Implementierung des üblichen quotierten Tabellenformats. IB-Flex- und PDF-Regeln wurden gegen die öffentlichen Quellen und Text-Fixtures von Portfolio Performance 0.90.0 (Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`) geprüft.

Referenzdateien im PP-Projekt: `name.abuchen.portfolio/src/name/abuchen/portfolio/datatransfer/ibflex/IBFlexStatementExtractor.java` sowie `pdf/TradeRepublicPDFExtractor.java`, `pdf/ScalableCapitalPDFExtractor.java` und `pdf/BaaderBankPDFExtractor.java` sowie `INGDiBaPDFExtractor.java`, `DkbPDFExtractor.java`, `ComdirectPDFExtractor.java` `ConsorsbankPDFExtractor.java` `SBrokerPDFExtractor.java` `CommerzbankPDFExtractor.java` `PostbankPDFExtractor.java` und `FinTechGroupBankPDFExtractor.java`. PP steht unter Eclipse Public License 1.0; der vollständige Lizenztext liegt in `LICENSE-PP.txt`. Urheber der PP-Referenzen sind Andreas Buchen und die jeweiligen Mitwirkenden des Projekts. Aus PP übernommene Test-Fixtures werden gesondert gekennzeichnet. Die Parserdateien mit Quellenverweis stehen ebenfalls unter EPL-1.0.

Eine Vorschau enthält neue Wertpapiere, Buchungen, Warnungen und Fehler. Jede Fehlermeldung muss das persistierende Übernehmen der gesamten Vorschau verhindern. Käufe/Verkäufe erzeugen ein Paar mit gemeinsamer `crossEntryId`; Beträge sind positive unskalierte Dezimalstrings. Gebühren/Steuern liegen ausschließlich auf der Depotseite. Die Quelldaten werden niemals in Zahlen vom binären Gleitkommatyp gespeichert.

CSV unterstützt Komma, Semikolon und Tabulator, quotierte mehrzeilige Felder, deutsche und ISO-Daten, konfigurierbare Spalten und Dezimaltrennzeichen. Beträge sind Nettobeträge. Exporte mit mehreren Konten/Depots müssen vor dem Import auf ein Ziel getrennt werden; eine stillschweigende Verdopplung von Gegenbuchungen ist nicht erlaubt.

IB Flex unterstützt Ausführungen in STK/ETF/BOND/OPT mit Multiplikator, stornierte Trades, Netto-Betrag, Provision, Steuern und die dokumentierten Kontobuchungsarten. Einfache Corporate Actions, SalesTax und CASH-Währungstrades mit expliziten Zielkonten sind anhand synthetischer Originalreferenzen geprüft. Mehrere IB-Konten, nicht belegte Fremdwährungsprovisionen, Transfer/FxTransaction-Abschnitte und negative Dividendenkorrekturen werden ausdrücklich abgewiesen. Das ist keine vollständige IB-Flex-Parität.

Die 293 Text-Fixtures `{traderepublic,scalablecapital,baaderbank,ingdiba,dkb,comdirect,consorsbank,sbroker,commerzbank,postbank,fintechgroupbank}-*.txt` stammen unverändert aus den jeweiligen PP-Testordnern unter `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/`. Die Dateien `synthetic-*` wurden für dieses Projekt erstellt. Die PDF-Parser decken die belegten deutschen Kauf-/Verkaufs-, Sparplan- und Dividendenlayouts ab. Dividenden mit belegten Wechselkursen enthalten die ursprüngliche Wertpapierwährung sowie GROSS_VALUE-Einheiten mit Fremdwährungsbetrag und Kurs. Unbekannte Dokumentarten, Stornos, Reklassifizierungen, mehrere ISINs und nicht vollständig aufgelöste Netto-Abrechnungen liefern Fehler. Die Existenz eines Bankparsers ist keine Unterstützung aller Dokumentvarianten dieser Bank.

Die 22 Textdateien unter `../import-rejections/` stammen ebenfalls unverändert aus dem öffentlichen PP-Testbestand und stehen unter derselben EPL-1.0-Lizenz. Sie prüfen bewusste Ablehnungen, nicht akzeptierte Importparität.

Postbank-Vorabpauschale02 ist ein ausdrücklich ausgewiesener steuerfreier Skip und kein akzeptierter finanzieller Geschäftsvorfall. Die native Vorschau erzeugt daraus weder Nullbuchung noch neues Wertpapier.

FinTechGroupBank/Flatex: Alle 39 aufgenommenen öffentlichen Belege bleiben bytegleich zu PP0.90.0. Alle 39 Texte sind gültiges UTF-8. Oracle und nativer Testdecoder folgen bei späteren ungültigen Eingaben der UTF-8-Ersatzregel des originalen Testlesers. Die unveränderten Quellbytes werden gehasht.

Vier zusätzliche `synthetic-fintech-fx-*`-Texte sind gezielte Ableitungen öffentlicher Originalfixtures: drei Rundungsfälle und ein ausdrücklich abgewiesener nichtnulliger Gebühren-Auslassungsfall. Sie zählen nicht als zusätzliche ursprüngliche Bankkorpusfälle.

`synthetic-csv-fx-scenarios.json` und `synthetic-csv-fx-buy.csv` sind synthetische Projektdaten. Die Szenarien werden mit expliziten Original-Spaltenformaten durch den unveränderten PP-CSV-Extractor ausgeführt; sie sind keine übernommenen Bankbelege und erhöhen den PDF-Korpusnenner nicht.
