# C24-Kontoauszüge

Die acht Textdateien stammen bytegleich aus dem PP-0.90.0-Tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/c24bankgmbh/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`C24BankGmbHPDFExtractor` für alle acht Testdateien. Der Lauf verwendet eine
Kopie der Repository-Oracle mit registriertem C24-Extractor. Die Eingabe-,
JAR- und Oracle-Prüfsummen stehen im JSON. Mit der integrierten Registrierung
lässt sich der Fallbestand erneut ausführen:

```sh
python3 tools/oracle/run-pdf.py c24 reference/c24/Kontoauszug*.txt
```

Der geprüfte Umfang umfasst normale und vorläufige EUR-Auszüge, 67
Kontobuchungen einschließlich drei taggleich zugeordneter Steuerbeträge sowie
mehrzeilige Buchungsnotizen und das Erkennen von Seitenwechseln. Die Beträge der Zinsbuchungen
entsprechen den Originalwerten und enthalten den Steuerbetrag als separate
Einheit. Die abgedruckten Salden dienen wegen der anonymisierten Vorlagen
nicht als Vergleichswerte. Fremdwährungszeilen und mehrdeutige Steuerzuordnungen
werden abgewiesen. Die Referenzen enthalten extrahierten Text.
