# Fachfunktionen der zweiten nativen Testrunde

## Bestandslisten aus CSV

Eine Bestandszeile erzeugt einen Kauf im ausgewählten Depot und eine gleich hohe Belastung auf dem ausgewählten Konto. `Wert` enthält den Gesamtwert der Zeile, `Stück` die Anzahl. Konto-, Buchungs- und Wertpapierwährung müssen übereinstimmen. Ein optionaler Kurs wird als historischer Tageskurs des Wertpapiers gespeichert. Buchungs- und Kursdatum fallen bei leerem Feld auf den lokalen Kalendertag zurück. Eine Uhrzeit benötigt ein Buchungsdatum und das Format `HH:mm`.

Der Import liest UTF-8-Dateien bis 10 MB. Trennzeichen, Dezimaltrennzeichen und Spaltenüberschriften lassen sich zuordnen. Mindestens eine Kennung oder ein Wertpapiername ist erforderlich. Optionale befüllte Zielnamen müssen den ausgewählten Zielen entsprechen. Neue Wertpapiere und Kursänderungen stehen in der Vorschau. Eine Mischdatei zeigt gültige Zeilen und Fehler. Jeder Fehler sperrt die gesamte Übernahme. Dazu gehören Nullstücke, nicht zugeordnete befüllte Spalten, widersprüchliche Tageskurse, ungültige Beträge und nicht belegte Fremdwährung. Die Vorschau ist an das Projekt und die Revision gebunden. Käufe, Gegenbuchungen und Kursänderungen bilden einen gemeinsamen SQLite-Änderungsschritt. Ein erneutes Einlesen derselben Datei kann Käufe erneut erzeugen.

Vier der 14 original ausgeführten Fälle sind Schutzgrenzen: abweichende bestehende Wertpapierwährung, Nullstücke, fehlende Stückzahl und ungültiger Kurs. Die zehn übrigen Fälle vergleichen die tatsächlichen Kaufpaare und Kurswerte. Der PP-Oracle verwendet `CSVPortfolioExtractor` und `InsertAction` mit zugeordneten Originalspalten. Der PP-Dateidialog und sein Texttokenizer sind außerhalb des Vergleichs.

## Lieferungsrichtung korrigieren

Das Buchungsjournal kann eine einzelne selbstständige Ein- oder Auslieferung in die andere Richtung ändern. Vor der Bestätigung zeigt die App alten und neuen Nettobetrag sowie das erhaltene Brutto. Stückzahl, Datum, Wertpapier, Buchungs-ID, Gebühren, Steuern und XML-Metadaten bleiben erhalten. Die Vorschau sperrt verbundene Buchungen, negative Zielbeträge und fehlende oder widersprüchliche Fremdwährungsangaben. Die Änderung verwendet einen revisionsgebundenen SQLite-Schritt mit XML-Exportprüfung.

Sieben Fälle führen die Originalaktion `RevertDeliveryAction` aus. Sie belegen beide Richtungen, Gebühren und Steuern, explizite FX-Einheiten, einen Nullbetrag und die Rückkehr zum Ausgangswert bei zweimaliger Umkehr. Eigenständige Merger-, Spin-off- und Belegstornoabläufe sind weiterhin gesonderte Aufgaben.

## Investitionsübersicht im Dashboard

Die Jahreszeilen zeigen zwölf Kalendermonate, Jahressumme und optional den Monatsdurchschnitt. Der Originalzeitraum wird auf volle Monate erweitert. Ein am Monatsende liegender Beginn schließt diesen Monat aus. Berücksichtigte Monate ohne Bewegungen zeigen Null. Die Auswahl unterscheidet Käufe und Einlieferungen von Zugängen abzüglich Verkäufen und Auslieferungen. Brutto berücksichtigt die ausgewiesenen Gebühren und Steuern. Fremdbeträge werden am Buchungstag mit dem historischen Kurs umgerechnet. Fehlt dieser, meldet das Widget die Lücke.

Acht Originalfälle führen `InvestmentHeatmapWidget` mit den unveränderten PP-Bibliotheken aus. Verglichen werden der gesamte Mandant, ein gefiltertes Depot, eine 50-Prozent-Gruppe, die externe Seite eines Depotübertrags, Brutto/Netto, Kaufmodus, Original-FX-Kurse, Monatsgrenzen und der Durchschnitt. Der native Vergleich umfasst 111 Zellen einschließlich leerer Monate. Weitere frei konfigurierte oder nicht zuordenbare Originalfilter und unbekannte Layoutoptionen bleiben geschützt.

Die Quell- und Referenzprüfsummen stehen in `reference/native-iteration-2-domain.comparison.json`.
