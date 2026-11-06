# Chase Tagesgeld

`Kontoauszug01.txt` und `Kontoauszug02.txt` stammen bytegleich aus dem
PP-0.90.0-Tag (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/chase/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`ChasePDFExtractor` für beide öffentlichen Testdateien. Die Eingabe-,
JAR- und Oracle-Prüfsummen stehen im JSON. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py chase reference/chase/Kontoauszug*.txt
```

Verglichen wurden vier Buchungen deutscher EUR-Tagesgeldauszüge mit
Überweisungsnotizen und drei geordneten Steuerbeträgen einschließlich
der ausdrücklich ausgewiesenen Null-Kirchensteuer. Der gedruckte
Zinsbetrag entspricht der Nettogutschrift und wird wie im Original
übernommen. Vermögen prüft die laufenden Kontostände und Auszugssummen.
Andere Kontowährungen, unbekannte Buchungszeilen und uneindeutige
Steuerabzüge werden abgewiesen. Die Referenzen enthalten extrahierten Text.
