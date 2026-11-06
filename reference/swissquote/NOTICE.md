# Swissquote und Yuh

Die 44 öffentlichen Textauszüge stammen bytegleich aus Portfolio Performance
0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/swissquote/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`SwissquotePDFExtractor` für den vollständigen öffentlichen Korpus. Die
Prüfsummen der Eingaben, des JARs und der Oracle stehen in der Ergebnisdatei.
Für Bitcoin erhält der Originalextraktor die CoinGecko-Stammdaten lokal.

- 38 Belege mit 44 Buchungen sind vollständig verglichen. Geprüft sind
  Schweizer und englische Wertpapierabrechnungen, Bruchstücke, Optionen
  mit Kontraktmultiplikator, Bitcoin-Kauf, Dividenden, Kapitalgewinne,
  Optionsprämien, Zahlungsverkehr und Kontoauszüge. NKNs bleiben im
  WKN-Feld erhalten. Wechselkurse aus den beiden DKK-Abrechnungen werden
  beim Vergleich auf die zwölf Dezimalstellen des nativen Modells gerundet.
- Die beiden Kontoauszüge übernehmen die im Original unterstützten
  Gebühren, Sollzinsen und Eingänge. Eine Warnung weist auf zusätzlich
  enthaltene Zusammenfassungen von Handel, Ertrag und Umbuchung hin. Für
  diese Buchungen werden Einzelbelege benötigt. Konten für alle
  übernommenen Währungen müssen eindeutig zugeordnet sein.
- Sechs Belege bleiben vollständig gesperrt. Titelumbuchung und
  Optionsverfall sind im Original als nicht importierbar markiert.
  `Kauf05.txt` enthält einen Trading Credit, den das Original bei der
  Provision unberücksichtigt lässt. `Sell01.txt` enthält eine ausgewiesene
  Provision von 2,75 CHF, die im Original fehlt. `Dividende14.txt` weist
  23,29 USD Quellensteuer aus. Das Original errechnet aus der gerundeten
  CHF-Angabe 23,30 USD. `Zinsabrechnung01.txt` enthält mehrere
  Währungsspalten. Das Original ordnet die ausgewiesenen CHF-Gegenwerte
  den USD- und EUR-Buchungen zu.

`coverage.json` führt die geprüften und gesperrten Belege einzeln auf.
`probes/ZinsabrechnungCHF.txt` ist der erste, unveränderte Abschnitt
aus `Zinsabrechnung01.txt` bis einschließlich der Absenderzeile und
belegt die Zinsregel für eine einzelne Währung. Die weiteren Originalproben
prüfen vorhandene CHF-Wertpapiere in Handel und Ertrag. Die automatisierten
Prüfungen verwenden extrahierten Text und umfassen auch XML-Rundreisen,
Gegenbuchungen und Sperren bei widersprüchlichen Beträgen oder Konten.

```sh
python3 tools/oracle/run-pdf.py swissquote reference/swissquote/*.txt
python3 tools/oracle/run-pdf.py swissquote reference/swissquote/probes/ZinsabrechnungCHF.txt
PP_PDF_SECURITY_ISIN=DK0010268606 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py swissquote reference/swissquote/Kauf03.txt reference/swissquote/Verkauf02.txt
PP_PDF_SECURITY_ISIN=SE0015811955 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py swissquote reference/swissquote/Dividende12.txt
PP_PDF_SECURITY_ISIN=US82889N6739 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py swissquote reference/swissquote/Dividende08.txt
```
