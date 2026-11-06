# Tradegate AG

Die 19 Textdateien stammen bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/tradegateag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`TradegateAGPDFExtractor`. Eingabe-, JAR- und Oracle-Prüfsummen
stehen im JSON. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py tradegateag reference/tradegateag/*.txt
```

Der Korpus belegt sechs EUR-Handelsabrechnungen einschließlich einer
Teilausführung zum Mischkurs und eines Sparplans, fünf Dividendenbelege
mit EUR- und USD-Ausschüttungen, drei Steuerausgleiche, zwei
Kontobewegungen und zwei belastete Vorabpauschalen. Die steuerfreie
Vorabpauschale erzeugt einen Hinweis. Die nativen Prüfungen vergleichen
Stückzahlen, Zeitpunkte, Wertpapierkennungen, Notizen und geordnete
Steuer- und Deviseneinheiten. Das gedruckte Dividenden-Ex-Datum
wird wie im Original hier nicht als Buchungsmetadatum übernommen.

Nicht belegte FX-Handelsabrechnungen, nichtnullige Handelsgebühren,
unbekannte Kontoauszugszeilen und nichtnullige Rechnungsabschlüsse
werden abgewiesen. Die Referenzen enthalten extrahierten Text.
