# Suresse Direkt Bank

`Kontoauszug01.txt` und `Kontoauszug02.txt` stammen bytegleich aus dem
PP-0.90.0-Tag (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/suressedirektbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0, siehe
[`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`SuresseDirektBankPDFExtractor` für beide öffentlichen Testdateien.
`synthetic-tax-conflict.txt` ist eine davon abgeleitete Schutzprobe. Sie
weist 8,25 EUR Bruttozins, 1,25 EUR Steuer und 7,00 EUR Nettozins aus.
Kontogutschrift und neuer Saldo bestätigen 7,00 EUR. PP 0.90.0 zieht die
Steuer erneut ab und erzeugt eine Zinsbuchung über 5,75 EUR. Vermögen
weist diesen Modus ab, bis eine belegte Nettozuordnung vorliegt. Die
abweichende Originalausgabe steht in
`synthetic-tax-conflict.pp-0.90.0.json`.

Mit registriertem Extractor:

```sh
python3 tools/oracle/run-pdf.py suressedirektbank reference/suressedirektbank/Kontoauszug*.txt
python3 tools/oracle/run-pdf.py suressedirektbank reference/suressedirektbank/synthetic-tax-conflict.txt
```

Verglichen wurden Überweisungsreferenzen, steuerfreie EUR-Zinsabschlüsse,
Buchungsdatum und Zinsperiodenende in Originalreihenfolge. In einer Datei
dürfen fortlaufende Auszugsteile desselben Kontos und Jahres stehen.
Die nativen Prüfungen gleichen die Salden und die Zuordnung der Zinsanlage
mit der jeweiligen Buchungszeile ab. Die Referenzen enthalten extrahierten
Text.
