# Vermögen 0.2.1 testen

Plane fünf bis zehn Minuten ein. Halte für den PDF-Test einen textbasierten Kauf-, Verkaufs- oder Dividendenbeleg von Trade Republic bereit.

## 1. Eine eigene Testdatei öffnen

1. Entpacke das App-ZIP und öffne `Vermoegen.app` im Finder. Für einen isolierten Start kannst du im Terminal aus dem entpackten Ordner den folgenden Befehl ausführen. Die Startmaske verwendet den Testordner für ihre Dateiliste und schlägt ihn beim Anlegen einer Testdatenbank vor.

   ```sh
   open -n --env VERMOEGEN_DATA_DIR="$PWD/Vermoegen-Testdaten" "$PWD/Vermoegen.app"
   ```

2. Wähle **Neues Vermögen …** und speichere die Testdatei. Über **Ablage → Vermögen schließen** kehrst du zur Auswahl zurück. Wenn du mit einer Kopie eines vorhandenen Vermögens testen willst, erstelle sie über **Ablage → Datenbank sichern …** und öffne die Kopie über **Datei öffnen …** in der Startmaske. Über **Einstellungen → Im Finder zeigen** kannst du prüfen, welche Datei geöffnet ist.
3. Lege unter **Konten & Depots** ein Konto in der Buchungswährung des Belegs an. Für einen Kauf oder Verkauf lege auch ein Depot an und wähle das Konto als Verrechnungskonto. Wenn du bereits eine unverschlüsselte Portfolio-Performance-XML hast, kannst du stattdessen in die Testdatei über **Ablage → PP-XML importieren …** importieren. Der Import übernimmt die Daten in die geöffnete Datenbank und lässt die XML-Quelldatei unverändert.

## 2. Einen Trade-Republic-Beleg prüfen und übernehmen

1. Öffne **Import & Export → Buchungen importieren** und wähle **Wertpapierabrechnungen (PDF)**. Wähle die PDF-Datei, das Zielkonto und bei einem Kauf oder Verkauf das Zieldepot. Klicke auf **Importvorschau erstellen**.
2. Prüfe Dateistatus, Buchungsart, Datum, Ziel und Betrag. Wähle eine Buchungszeile und öffne **Buchungsdetails**. Dort stehen die erfasste Stückzahl, die einzelnen Gebühren und Steuern sowie Fremdwährungsbrutto, Wechselkurs und Gegenbuchung, sofern die Vorschau diese Angaben enthält. Vergleiche die Werte mit dem PDF.
3. Klicke bei passenden Werten auf **Buchungen übernehmen**. Die Buchung erscheint im Journal. Bei einem Kauf oder Verkauf kannst du in den jeweiligen Konto- und Depotansichten die beiden verknüpften Seiten prüfen.
4. Erstelle für denselben Beleg mit denselben Zielen erneut eine Vorschau. Mögliche Dubletten sind zunächst abgewählt. Schließe die zweite Vorschau mit **Abbrechen**. Wähle anschließend **Bearbeiten → Letzte Änderung rückgängig**. Die zugehörigen Buchungen verschwinden gemeinsam aus dem Journal.

Falls ein Beleg einen Fehler meldet, lies den Hinweis in der Vorschau. Bei mehreren Dateien kannst du die fehlerhafte Datei ausdrücklich abwählen und die verbleibenden Dateien prüfen.

## 3. Ein Wertpapier per CSV anlegen

Speichere diese zwei Zeilen als UTF-8-Datei `Wertpapier-Test.csv`.

```csv
Wertpapiername;Währung;Notiz
Testwert Papierprobe;EUR;Aus der Test-CSV
```

Wähle unter **Import & Export → Wertpapierstammdaten aus CSV** die Datei und klicke auf **Vorschau erstellen**. In einer frischen Testdatei zeigt die Vorschau ein neues Wertpapier mit Notiz. Nach **Alle Änderungen übernehmen** findest du es unter **Wertpapiere**.

## 4. Bestandsliste als Käufe importieren

Speichere diese Zeilen als UTF-8-Datei `Bestandsliste-Test.csv`.

```csv
Datum;Wertpapiername;Währung;Wert;Stück;Kursdatum;Kurs
2026-10-15;Testwert Papierprobe;EUR;125,25;1;2026-10-15;125,25
```

Öffne **Import & Export → Bestandsliste aus CSV**. Wähle die Datei, das EUR-Konto und das Testdepot. Prüfe in der Vorschau den Kaufbetrag und das Zielkonto. **Jede übernommene Zeile bucht einen Kauf und belastet das Konto.** Nach der Übernahme findest du beide Seiten im Journal. Lies die Datei danach erneut ein und prüfe, dass der mögliche Doppelimport zunächst abgewählt ist. Eine ausdrücklich ausgewählte Dublette wird als weiterer Kauf gebucht. **Bearbeiten → Letzte Änderung rückgängig** nimmt einen Import einschließlich neu angelegter Wertpapiere und gespeicherter Kurse zurück.

## 5. Lieferrichtung ändern

Wähle im Buchungsjournal eine einzelne Depot-Einlieferung oder Depot-Auslieferung ohne Gegenbuchung und öffne **Lieferung umkehren**. Vergleiche Richtung, alten und neuen Nettobetrag sowie das gleichbleibende Brutto. Bestätige in der Testdatei und nimm die Änderung anschließend über **Bearbeiten → Letzte Änderung rückgängig** zurück.

Wähle eine Zeile im Journal. Mit ⌘Z und ⇧⌘Z kannst du jetzt die Portfolioänderung zurücknehmen und wiederholen. Solange ein Textfeld aktiv ist, gelten dieselben Tasten für die Texteingabe.

## 6. Investitionen und Sparpläne ansehen

Füge unter **Dashboards** das Widget für die Investitions-Heatmap hinzu. In den Widgetoptionen kannst du zwischen Zugängen und saldierten Beträgen sowie zwischen Brutto und Netto wechseln und den Monatsdurchschnitt einblenden.

Öffne **Sparpläne → Sparplan hinzufügen**. Gib als Namen „Testeinlage“ ein, wähle **Einlage**, das Testkonto und den Betrag 25 in Kontowährung. Setze **Beginn** auf heute und wähle einen Monat Abstand. Lass die automatische Buchungserzeugung ausgeschaltet. Speichere den Plan und öffne über das Kalendersymbol die Terminansicht. Setze **Termine bis** auf zwei Monate nach Beginn und klicke auf **Fällige Termine prüfen**. Die fälligen Tage erscheinen als Liste. Mit **Abbrechen** schließt du die Vorschau, ohne Buchungen zu erzeugen.

## 7. Inaktive Einträge einblenden

Aktiviere unter **Einstellungen → Allgemein** den Schalter **Inaktive Einträge anzeigen**. Prüfe die Wertpapierliste und beide Listen unter **Konten & Depots**. Die Einstellung gilt für alle Portfolios und bleibt beim Wechsel der Datenbank und nach einem Neustart erhalten. Standardmäßig blendet Vermögen inaktive Einträge in diesen Listen aus.

Die Einstellung gilt auch für gefilterte Auswahlen, Bestandslisten sowie Wertpapiere und Depots in der Suche. Unter **Wertpapiere → Stammdaten** kannst du bei eingeschaltetem Schalter gezielt nur inaktive Wertpapiere anzeigen.

Buchungshistorien und berechnete Gesamtsummen bleiben vollständig. Wenn du einen bestehenden Eintrag bearbeitest, bleibt seine bisherige Auswahl erhalten, auch wenn sie inaktiv ist.

## Was diese Testversion abdeckt

Der Prüfstand und die Restliste im Versionsordner nennen die mit Portfolio Performance 0.90.0 verglichenen Dokumente und die Grenzen der Testversion.
