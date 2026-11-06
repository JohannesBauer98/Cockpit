# Bondora Capital

Die 18 öffentlichen Textdateien stammen bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bondoracapital/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`BondoraCapitalPDFExtractor`. Eingabe-, JAR- und Oracle-Prüfsummen
stehen im JSON. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py bondoracapital reference/bondoracapital/Kontoauszug*.txt
```

Verglichen wurden 307 Buchungen mit deutsch- und englischsprachigen
Zahlungsarten, verschiedenen Datumsformaten und Euro-Beträgen mit Punkt,
Komma, Apostroph oder Leerraum. Schrägstriche im Datum folgen wie im
Original der Reihenfolge Monat, Tag, Jahr. Rendite-Unterzeilen und
bekannte interne Bewegungen erzeugen keine zusätzliche Buchung.

Wenn jede sichtbare Buchungszeile und die Tabellen-Endsumme lesbar sind,
bleiben Teilbelege trotz widersprüchlicher Salden importierbar. Vermögen
zeigt die Saldenabweichung und ausgelassene interne Bewegungen in der
Vorschau an. Unbekannte oder abgeschnittene Tabellenzeilen, fehlende
Endsumme und Fremdwährungen sperren den Beleg. Die Referenzen enthalten
extrahierten Text.
