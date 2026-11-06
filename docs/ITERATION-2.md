# Vermögen 0.2 – Umfang und offene Aufgaben

Die zweite Testversion ist eine native SwiftUI-App für Apple Silicon ab macOS 14 mit einer lokalen SQLite-Datei. Portfolio Performance 0.90.0 XML ist das Austauschformat. Das Paket enthält eine lokal ad hoc signierte App.

## Neu in dieser Runde

- **Trade Republic.** 188 von 248 öffentlichen Dokumenten ergeben 244 exakt verglichene Originalbuchungen. Fünf weitere Dokumente ergeben geprüfte Hinweise ohne Buchung. Die 69 neuen finanziellen Treffer umfassen 24 deutsche oder spanische Kontoauszüge, zehn Kryptoabrechnungen, 18 internationale Handelsbelege oder IPO-Layouts, sieben Einzelbelege für Einzahlungen, Überweisungen oder Kartenentgelt und zehn Belege für ausgewählte Kapitalmaßnahmen oder Ausschüttungen. Alle 119 früheren finanziellen Treffer bleiben im Vergleich erhalten.
- **Bestandsliste aus CSV.** Eine Zeile erzeugt einen Kauf im gewählten Depot und belastet das gewählte Konto. Die Vorschau zeigt Käufe und optionale Kursänderungen. Dateistand, vollständige XML-Vorprüfung und ein atomarer SQLite-Schritt sichern die Übernahme mit gemeinsamem Undo.
- **Richtung einer Ein- oder Auslieferung umkehren.** Bei einer einzelnen Depotlieferung ohne Gegenbuchung bleibt der Bruttobetrag erhalten. Gebühren, Steuern und die gewählte Richtung bestimmen den neuen Nettobetrag. Die Vorschau vergleicht beide Beträge.
- **Investitions-Heatmap.** Der Bericht berücksichtigt ganze Kalendermonate, wahlweise Zugänge allein oder Zugänge abzüglich Abgänge. Brutto und Netto sind wählbar. Jahressumme und optionaler Monatsdurchschnitt stehen neben den Monatswerten.
- **Native Oberfläche.** Die Seitenleiste bündelt die vorhandenen Ziele. In der Übersicht wechseln Vermögensverlauf und Rendite im selben Diagrammbereich. Kennzahlen, Positionen und Aufteilung stehen beieinander. Import, Vorschau und Tabellen wurden überarbeitet. Journal, Suche und Detailnavigation unterscheiden Konto und Depot auch bei gleicher ID.

## Tatsächlich geprüft

- Je 5.964 native Prüfungen in Debug und optimiertem Release, 1.556 Headless-Ansichts- und AppModel-Prüfungen und 19 Factorytests bestanden. Signatur, Prüfzähler und Build-Hashes stehen in `Pruefstand.json`.
- Das installierte PP-0.90.0-JAR lieferte die Originalwerte für die öffentlichen Banktexte. Der TR-Vergleich enthält 188 finanzielle und fünf leere XML-Rundläufe. Bei drei spanischen Wertpapiernamen wird das abschließende Leerzeichen für XML normalisiert. Die Bestandslisten-CSV wurde in 14 Originalfällen geprüft, davon zehn erfolgreiche Vergleiche und vier native Schutzfälle. Zur Lieferrichtung liefen sieben Fälle mit der originalen Aktion. Acht Fälle mit dem originalen Investitions-Widget belegen 111 Berichtszellen.
- Der gezielte SQLite-Test prüft Projektwechsel, konkurrierende Änderungen, XML-Erhalt, Wiederöffnen und gemeinsames Undo/Redo der Bestandsliste. Die private unverschlüsselte Beispielreferenz stimmte bei einer frischen Originalberechnung in sieben Bereichen überein.
- Die sichtbare Probe mit synthetischen Daten bestätigte App-Start, Übersicht mit Diagrammwechsel, CSV-Vorschau und Kauf im Journal, Änderung einer Einlieferung zur Auslieferung sowie Krypto-PDF-Vorschau mit Stückzahl, Gebühr und Gegenbuchung. Nach Übernahme und Rücknahme aller drei Teständerungen war der XML-Export wieder bytegleich mit der Ausgangsdatei.

## Bekannte Konflikte

1. **Trade-Republic-Belege mit widersprüchlichen Werten.** Dividende12/19/25 und AccountStatementSummary01 bleiben gesperrt. Weitere 47 Fälle scheitern in Portfolio Performance 0.90.0. Die fallweisen Ursachen stehen im Trade-Republic-Inventar.
2. **Gruppengewichte bei gleicher ID.** Die Navigation und das Journal unterscheiden Konto und Depot nach Typ. Gruppengewichte verwenden weiterhin die gemeinsame ID und können für ein solches Paar nicht getrennt gespeichert werden.
3. **Rückgängig per Tastatur.** Bei dieser Probe erreichte die falsche physische Taste das Journal. Die spätere Kontrolle mit dem deutschen Tastaturlayout bestätigte ⌘Z und ⇧⌘Z im unveränderten Build 0.2.0. Auch die Menüaktion hat alle drei Änderungen zurückgenommen.
4. **CSV-Anzeige.** Bei einer einzelnen Buchung verwendet die Vorschau stellenweise den Plural und zeigt Datum sowie Geld im technischen Format.
5. **Bereits importierte TR-Buchungen.** Ein korrigierter Parser erkennt neue Belege mit den überprüften Werten. Die Bestandsbuchungen bleiben bestehen und erneute Vorschauen unterliegen der Dublettenprüfung. Eine nachträgliche Korrekturfunktion fehlt.

## Noch nicht implementiert

1. **Trade Republic.** Vier Zuordnungsfälle für Stornos oder Gegenbelege benötigen einen eigenen, überprüfbaren Abgleich. Der Kontoauszug ersetzt bei Wertpapiergeschäften die Einzelabrechnung nicht.
2. **Kapitalmaßnahmen und Bestandslisten.** Allgemeine Abläufe für Abspaltungen, Fusionen und Stornos fehlen. Der Bestandslistenimport deckt Kaufbuchungen in gemeinsamer Konto- und Wertpapierwährung ab. Komplexe FX-Fälle, gemischte Ziele je Datei und Dublettenabgleich beim erneuten Einlesen fehlen.
3. **Fachberichte.** Vorsteuer-, Klassifizierungs- und frei kombinierte Datenreihen sind teilweise verfügbar. Komplexe Short-Überträge und tagesgleiche Losreihenfolgen bleiben nur im dokumentierten Umfang abgedeckt.
4. **Weitere Banken.** DAB, Onvista und DEGIRO bleiben isolierte Entwicklungsstände.

## Noch ungeprüft oder nur teilweise belegt

1. Echter PP-ID-Login und authentifizierter Keychain-Ablauf mit persönlichem Zugang.
2. Persönliche Schlüssel und sämtliche Konfigurationen kostenpflichtiger Anbieter.
3. Vollständige Bildschirmabnahme aller Dialoge, Tastatur- und Fokuspfade, Mehrfensterbetrieb sowie importierter Berichtskonfigurationen.
4. Remote-Ausführung der eingerichteten CI und allgemeine Kompatibilität sämtlicher PP-XML-Varianten.

## Referenzen

Die Belege und Detailgrenzen sind in `docs/IMPORT_GAPS.md`, `docs/VERIFICATION.md`, `factory/features.json` und unter `reference/` im Quellcodepaket verzeichnet.

Für den Umbau der Oberfläche dienten die öffentlich zugänglichen Ansichten von Finanzfluss als Gestaltungsreferenz. [Copilot](https://www.finanzfluss.de/copilot/), [Dashboard](https://www.finanzfluss.de/copilot/hilfe/dashboard/), [Investment-Seite](https://www.finanzfluss.de/copilot/hilfe/investment-seite/), [Portfolios und Konten](https://www.finanzfluss.de/copilot/hilfe/portfolios-und-konten/).
