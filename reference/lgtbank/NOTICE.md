# LGT Bank AG

Die 13 öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/lgtbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`LGTBankPDFExtractor`. Verglichen wurden 13 Buchungen aus fünf Käufen
einschließlich einer NAV-Zeichnung, drei Verkäufen und fünf
Barausschüttungen. Die Belege decken CHF, DKK, EUR und USD,
Schweizer Zahlenformate, Auftragsnummern, Valoren sowie Steuer-
und Gebührenarten ab.

Zwei zusätzliche Originalvergleiche in `variants.pp-0.90.0.json`
prüfen den Import derselben ISIN aus Handel und Barausschüttung in
beiden Reihenfolgen. Der bereits angelegte Titel behält seine Kennung,
auch wenn der zweite Beleg statt WKN den Valor oder statt Valor die WKN
ausweist. Eine Ausführungsanlage mit abweichender Auftragsnummer
erzeugt keine zusätzliche Buchung.

Die Referenzen verwenden extrahierten Text. Weitere Beleglayouts und
Währungsumrechnungen sind durch diese Prüfungen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py lgtbank reference/lgtbank/*.txt
python3 tools/oracle/run-pdf.py lgtbank --combine reference/lgtbank/Kauf03.txt reference/lgtbank/Dividende05.txt
```
