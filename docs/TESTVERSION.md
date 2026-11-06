# Vermögen testen

Plane fünf bis zehn Minuten ein. Halte für den PDF-Test einen textbasierten Kauf-, Verkaufs- oder Dividendenbeleg von Trade Republic bereit.

## 1. Eine eigene Testdatei öffnen

1. Entpacke das App-ZIP und öffne `Vermoegen.app` im Finder.
2. Lege über **Ablage → Neues Vermögen …** eine separate Datei wie `Vermögen-Test.sqlite` an. Wenn du mit einer Kopie eines vorhandenen Vermögens testen willst, erstelle sie über **Ablage → Datenbank sichern …** und öffne die Kopie über **Ablage → Vermögen öffnen …**. Über **Einstellungen → Im Finder zeigen** kannst du prüfen, welche Datei geöffnet ist.
3. Lege unter **Konten & Depots** ein Konto in der Buchungswährung des Belegs an. Für einen Kauf oder Verkauf lege auch ein Depot an und wähle das Konto als Verrechnungskonto. Wenn du bereits eine unverschlüsselte Portfolio-Performance-XML hast, kannst du stattdessen in die Testdatei über **Ablage → PP-XML importieren …** importieren. Der Import übernimmt die Daten in die geöffnete Datenbank und lässt die XML-Quelldatei unverändert.

## 2. Einen Trade-Republic-Beleg prüfen und übernehmen

1. Öffne **Import & Export → Buchungen importieren** und wähle **Wertpapierabrechnungen (PDF)**. Wähle die PDF-Datei, das Zielkonto und bei einem Kauf oder Verkauf das Zieldepot. Klicke auf **Importvorschau erstellen**.
2. Prüfe Dateistatus, Buchungsart, Datum, Ziel und Betrag. Wähle eine Buchungszeile und öffne **Buchungsdetails**. Dort stehen die erfasste Stückzahl, die einzelnen Gebühren und Steuern sowie Fremdwährungsbrutto, Wechselkurs und Gegenbuchung, sofern die Vorschau diese Angaben enthält. Vergleiche die Werte mit dem PDF.
3. Klicke bei passenden Werten auf **Buchungen übernehmen**. Die Buchung erscheint im Journal. Bei einem Kauf oder Verkauf kannst du in den jeweiligen Konto- und Depotansichten die beiden verknüpften Seiten prüfen.
4. Erstelle für denselben Beleg mit denselben Zielen erneut eine Vorschau. Mögliche Dubletten sind zunächst abgewählt. Schließe die zweite Vorschau mit **Abbrechen**. Nimm anschließend den ersten Import mit **⌘Z** zurück. Die zugehörigen Buchungen verschwinden gemeinsam aus dem Journal.

Falls ein Beleg einen Fehler meldet, lies den Hinweis in der Vorschau. Bei mehreren Dateien kannst du die fehlerhafte Datei ausdrücklich abwählen und die verbleibenden Dateien prüfen.

## 3. Ein Wertpapier per CSV anlegen

Speichere diese zwei Zeilen als UTF-8-Datei `Wertpapier-Test.csv`.

```csv
Wertpapiername;Währung;Notiz
Testwert Papierprobe;EUR;Aus der Test-CSV
```

Wähle unter **Import & Export → Wertpapierstammdaten aus CSV** die Datei und klicke auf **Vorschau erstellen**. In einer frischen Testdatei zeigt die Vorschau ein neues Wertpapier mit Notiz. Nach **Alle Änderungen übernehmen** findest du es unter **Wertpapiere**.

## 4. Sparplantermine ansehen

Öffne **Sparpläne → Sparplan hinzufügen**. Gib als Namen „Testeinlage“ ein, wähle **Einlage**, das Testkonto und den Betrag 25 in Kontowährung. Setze **Beginn** auf heute und wähle einen Monat Abstand. Lass die automatische Buchungserzeugung ausgeschaltet. Speichere den Plan und öffne über das Kalendersymbol die Terminansicht. Setze **Termine bis** auf zwei Monate nach Beginn und klicke auf **Fällige Termine prüfen**. Die fälligen Tage erscheinen als Liste. Mit **Abbrechen** schließt du die Vorschau, ohne Buchungen zu erzeugen.

## Was diese Testversion abdeckt

Bei Trade Republic stimmen die Buchungswerte für **119 von 248 öffentlichen Belegen** mit Portfolio Performance 0.90.0 überein. Dazu zählen geprüfte Varianten von Käufen, Verkäufen, Dividenden, Zinsen und belasteten Vorabpauschalen. Weitere Varianten wie bestimmte Kontoauszüge und Stornos bleiben offen. Vermögen ist in diesem Stand kein vollständiger Ersatz für Portfolio Performance.
