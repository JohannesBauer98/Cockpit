# Bank SLM AG

Die sieben öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bankslm/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`BankSLMPDFExtractor`. Die sieben Buchungen umfassen drei Käufe,
zwei Verkäufe und zwei Dividenden. Der Vergleich deckt die älteren
Abrechnungen der Spar + Leihkasse Münsingen, Schweizer Zahlenformate,
Teilausführungen, die Handelsumrechnung von EUR nach CHF sowie
Schweizer und ausländische Steuern ab.

`variants.pp-0.90.0.json` enthält zwei Originalvergleiche für die
Wiederverwendung des Valor aus der Dividendenabrechnung bei einem
anschließenden Kauf oder Verkauf. Ein dritter Vergleich prüft eine
EUR-Dividende mit bestehendem CHF-Wertpapier. Der ausgewiesene
CHF-Gegenwert ändert die Buchungswährung der EUR-Dividende nicht.

Die Prüfungen verwenden extrahierten Text. Weitere Beleglayouts sind
durch diese Referenzen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py bankslm reference/bankslm/*.txt
python3 tools/oracle/run-pdf.py bankslm --combine reference/bankslm/Dividende02.txt reference/bankslm/Kauf01.txt
PP_PDF_SECURITY_ISIN=FI0009000681 PP_PDF_SECURITY_CURRENCY=CHF python3 tools/oracle/run-pdf.py bankslm reference/bankslm/Dividende02.txt
```
