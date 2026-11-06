# akf bank

Die 13 öffentlichen Textdateien stammen bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/akfbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`AkfBankPDFExtractor`. Eingabe-, JAR- und Oracle-Prüfsummen stehen
im JSON. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py akfbank reference/akfbank/Kontoauszug*.txt
```

Verglichen wurden 27 Buchungen in Originalreihenfolge mit sechs
Steuereinheiten. Der belegte Umfang umfasst EUR-Gutschriften,
Überweisungen, Gebühren, Festgeldanlage, Sparkontokündigung und
Zinsabschlüsse. Das Buchungsdatum ist die ausgewiesene Valuta. Bei
mehreren Zinsperioden hängen unmittelbar folgende, gleichdatierte
Steuerabzüge wie im Original am letzten Zinsblock. Vermögen prüft
Anfangs-, Buchungs- und Endsaldo sowie eindeutige Steuerzuordnungen.
Andere Kontowährungen, unbekannte Buchungsarten und zusammengesetzte
Auszüge werden abgewiesen. Die Referenzen enthalten extrahierten Text.
