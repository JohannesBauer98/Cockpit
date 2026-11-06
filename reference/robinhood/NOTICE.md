# Robinhood Financial LLC

Der öffentliche Textbeleg stammt bytegleich aus Portfolio Performance 0.90.0
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/robinhood/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0.
Die Lizenz liegt unter [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`RobinhoodPDFExtractor`. Der zusätzliche synthetische Text unter
`probes/` vergleicht mehrdeutige sowie unzugeordnete Quellensteuern und
einen Eingang vom IRA-Konto. Die Prüfsummen der Oracle und Eingaben stehen
in den Ergebnisdateien.

Die Prüfung umfasst das belegte Kontoauszugslayout für ein privates
US-Brokerage-Konto in USD. Vor dem Zusammenführen eindeutig zugeordneter
Quellensteuern stimmen die Bewegungen mit den Soll- und Habensummen der
Aktivitätstabelle überein. Ausstehende Handelsabrechnungen und interne
Sweep-Bewegungen bleiben wie im Original außerhalb des Imports.
Der Auszug enthält keinen Ex-Tag. Die neunstellige CUSIP bleibt wie im
Original im WKN-Feld. Der Nachweis verwendet extrahierten Text und
synthetische Ziele.

Die Originalausgaben lassen sich mit der Registrierung des Adapters
erneut erzeugen.

```sh
python3 tools/oracle/run-pdf.py robinhood reference/robinhood/*.txt
python3 tools/oracle/run-pdf.py robinhood reference/robinhood/probes/*.txt
```
