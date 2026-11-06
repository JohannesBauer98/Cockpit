# Volksbank Wien

`Kauf01.txt` und `Dividende01.txt` stammen bytegleich aus dem
PP-0.90.0-Tag (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/volksbankwien/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`VolksbankWienPDFExtractor` für beide öffentlichen Testdateien.
`synthetic.pp-0.90.0.json` verwendet eine davon abgeleitete Dividende
mit Gutschrift und zwei einbehaltenen Steuern. Die Eingabe-, JAR- und
Oracle-Prüfsummen stehen in beiden Dateien. Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py volksbankwien reference/volksbankwien/Kauf01.txt reference/volksbankwien/Dividende01.txt
python3 tools/oracle/run-pdf.py volksbankwien reference/volksbankwien/synthetic-positive-dividend.txt
```

Der belegte Umfang umfasst den EUR-Dauerauftragskauf mit Fondskaufspesen,
Dividenden mit Ex-Datum und die getrennte Steuerbuchung bei einer
Dividendenbelastung. Vermögen gleicht Stückzahl und Kurs, Brutto, Spesen,
Steuern und den gedruckten Verrechnungskontobetrag ab. Weitere
Handelsarten, Fremdwährung und Stornos bleiben außerhalb des geprüften
Umfangs. Die Referenzen enthalten extrahierten Text.
