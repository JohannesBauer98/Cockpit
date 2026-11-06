# Bank11-Kontoauszüge

Die zwei Textdateien stammen bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bank11/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`Bank11PDFExtractor` für beide öffentlichen Testdateien. Eingabe-, JAR-
und Oracle-Prüfsummen stehen im JSON. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py bank11 reference/bank11/Kontoauszug*.txt
```

Verglichen wurden 34 EUR-Buchungen in Originalreihenfolge. Sie umfassen
Überweisungsgutschriften, Überweisungsaufträge, eine Umbuchung und
Habenzinsen. Vermögen gleicht zusätzlich die Beträge mit den gedruckten
Anfangs- und Endsalden ab. Unbekannte Buchungszeilen, Fremdwährung und
Dokumente mit mehrdeutiger Kontonummer oder Auszugsnummer werden abgewiesen.
Die Referenzen enthalten extrahierten Text.
