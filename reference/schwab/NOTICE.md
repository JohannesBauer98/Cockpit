# Charles Schwab & Co., Inc.

Der öffentliche Textbeleg stammt bytegleich aus Portfolio Performance 0.90.0
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/schwab/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0.
Die Lizenz liegt unter [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

Die Originaldateien mit Endung `.pp-0.90.0.json` stammen aus Läufen mit dem
installierten JAR und `SchwabPDFExtractor`. Der künstliche Auszug unter
`probes/` belegt mehrere ADR-Gebühren bei gleichem Buchungstag und Ticker.

Verglichen sind USD-Käufe einschließlich einer Wiederanlage, Dividenden,
Buchungstage aus mehrseitigen Auszügen und Gebühren für ADR-Dividenden.
Die nativen Buchungen werden mit der Abschlusssumme des Auszugs abgestimmt.
Anteile werden für Käufe übernommen. Dividenden weisen in diesem Layout
keine Stückzahl aus. Das Wertpapier wird über Ticker und Name zugeordnet.
Die Referenzen verwenden extrahierten Text.

Mit registriertem Adapter und Ticker-Ausgabe der Oracle sind die
Originalausgaben erneut ausführbar.

```sh
python3 tools/oracle/run-pdf.py schwab reference/schwab/*.txt
python3 tools/oracle/run-pdf.py schwab reference/schwab/probes/*.txt
```
