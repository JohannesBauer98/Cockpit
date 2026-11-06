# easybank AG

Die 79 öffentlichen Belegtexte stammen bytegleich aus Portfolio Performance
0.90.0 (Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/easybankag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`EasyBankAGPDFExtractor` für diese Texte. Der Vergleich umfasst 75
importierbare Belege mit 81 Buchungen.

| Beleggruppe | Texte | Buchungen |
| --- | ---: | --- |
| Käufe | 35 | 35 Käufe einschließlich Sparplänen, Teilausführungen, Anleihekauf und USD-Abrechnung |
| Verkäufe | 8 | 8 Verkäufe einschließlich Tilgung und Spitzenverkauf, 4 Steuergutschriften |
| Dividenden und Erträge | 25 | 25 Ausschüttungen einschließlich Anleihezinsen, 2 Steuergutschriften |
| Steuerkorrekturen | 3 | 3 Steuerbelastungen einschließlich verrechneter Steuergutschrift |
| Verrechnungskontoauszüge | 4 | 3 Einzahlungen und 1 Kontoführungsgebühr |
| Dividendenstorno und Kapitalmaßnahmen | 4 | Import gesperrt, entsprechend der Buchungsfehler im Original |

Depotbuchungen im Verrechnungskontoauszug benötigen die jeweiligen
Wertpapierabrechnungen. Die Vorschau meldet diese Zeilen und etwaige
Saldoabweichungen. Bei der USD-Abrechnung `Kauf35.txt` prüft der
Import beide ausgewiesenen Devisenumrechnungen. Er übernimmt den
Buchungsbetrag und die vom Original konvertierten Gebühren und meldet
die verbleibende rechnerische Differenz.

Die Prüfungen verwenden extrahierten Text. Weitere PDF-Layouts sind
durch diese Referenzen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py easybankag reference/easybankag/*.txt
```
