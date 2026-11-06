# Volkswagen Bank

`Kontoauszug01.txt` stammt bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/volkswagenbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`VolkswagenBankPDFExtractor`. `synthetic.pp-0.90.0.json` verwendet
einen abgeleiteten Prüftext mit gewöhnlicher Gutschrift, gewöhnlicher
Belastung und Kirchensteuer. Die Eingabe-, JAR- und Oracle-Prüfsummen
stehen in beiden Dateien. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py volkswagenbank reference/volkswagenbank/Kontoauszug01.txt
python3 tools/oracle/run-pdf.py volkswagenbank reference/volkswagenbank/synthetic-regular-transfers-and-church-tax.txt
```

Der belegte Umfang umfasst EUR-Kontoauszüge, Gutschriften,
Belastungen und Habenzinsen mit eindeutig zugeordneten Steuern. Die
Buchung verwendet die gedruckte Wertstellung. Der Zinsbetrag wird um
die Steuerabzüge verringert und die Einheiten stehen in Originalreihenfolge.
Die native Prüfung stimmt die gebuchten Beträge mit dem Anfangs- und
Endsaldo ab. Unbekannte Buchungszeilen und uneindeutige Steuerzuordnungen
werden abgewiesen. Die Referenzen enthalten extrahierten Text.
