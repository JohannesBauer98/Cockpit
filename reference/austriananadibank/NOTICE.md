# Austrian Anadi Bank

`Kontoauszug01.txt`, `Kontoauszug02.txt` und `Kontoauszug03.txt` stammen
bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/austriananadibank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`AustrianAnadiBankPDFExtractor`. Die Auszüge 02 und 03 liefern zusammen
elf belegte Buchungen. In Auszug 01 ergeben die sichtbaren Buchungszeilen
den Tabellen-Endsaldo von 8.320,00 EUR. Der Kopf nennt einen Endsaldo
von 24.348,95 EUR und entsprechend höhere Gutschriften. Vermögen weist
den Auszug wegen der widersprüchlichen Salden ab.
`synthetic-reconciled-fixed-term-opening.txt` gleicht ausschließlich
Kopfgutschriften und Kopf-Endsaldo an die sichtbare Tabelle an.
PP liefert für diese Probe dieselben drei Buchungen wie für den
unveränderten Auszug. Der abgeleitete Vergleich enthält die
Festgeldanlage und steht in `synthetic.pp-0.90.0.json`.

Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py austriananadibank reference/austriananadibank/Kontoauszug*.txt
python3 tools/oracle/run-pdf.py austriananadibank reference/austriananadibank/synthetic-reconciled-fixed-term-opening.txt
```

Der belegte Umfang umfasst Überweisungen, Festgeldanlage, getrennte
Festgeldrückzahlung und Nettozinsen sowie Zinsabschlüsse mit
Kapitalertragsteuer. Vermögen gleicht Kopf-, Tabellen- und
Buchungssummen ab. Andere Kontowährungen, unbekannte Buchungsformen und
zusammengesetzte Auszüge werden abgewiesen. Die Referenzen enthalten
extrahierten Text.
