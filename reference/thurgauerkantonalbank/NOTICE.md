# Thurgauer Kantonalbank

`Kauf01.txt` stammt bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/thurgauerkantonalbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`ThurgauerKantonalbankPDFExtractor`. `synthetic.pp-0.90.0.json` verwendet
einen abgeleiteten Prüftext mit geringfügig geändertem Wechselkurs
und passender CHF-Belastung. Dabei korrigiert PP das um einen Rappen
abweichende CHF-Brutto und hängt dessen Einheit nach Steuern und Gebühren
an. Die Eingabe-, JAR- und Oracle-Prüfsummen stehen in beiden Dateien.

Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py thurgauerkantonalbank reference/thurgauerkantonalbank/Kauf01.txt
python3 tools/oracle/run-pdf.py thurgauerkantonalbank reference/thurgauerkantonalbank/synthetic-fx-rounding.txt
```

Der belegte Umfang ist ein prozentnotierter AUD-Anleihekauf mit
CHF-Verrechnung. Vermögen prüft Nominal, Prozentkurs, Marchzinsen,
Gebühren, Umsatzabgabe, AUD-Total und CHF-Belastung. Die Schweizer
Valornummer bleibt im WKN-Feld erhalten. Andere Währungspaare,
Handelsarten und widersprüchliche Abrechnungen werden abgewiesen.
Die Referenzen enthalten extrahierten Text.
