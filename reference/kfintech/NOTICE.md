# KFintech

Die drei öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/kfintech/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0.
Die Lizenz liegt unter [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`KFintechPDFExtractor` für alle drei Auszüge. Die Prüfsummen der Eingaben,
des JARs und der Oracle stehen in der Ergebnisdatei.

Verglichen sind Käufe und Sparpläne, Rückgaben, Fondswechsel, Ausschüttungen,
Steuer- und Gebührenzuordnungen, umgebrochene ISINs sowie die ursprünglichen
Buchungsnotizen. Die Vorschau weist auf ausgelassene SIP-Kaufstornos,
Folio-Zeilen ohne ISIN, fehlgeschlagene Käufe, Bestandskonsolidierungen
und nicht zu einem Fondswechsel zugeordnete STT-Zeilen hin. Zwei
Bestandseröffnungen erhalten wie im Original den symbolischen Wert
von 1 INR. Ein Konto in INR und für Handelsbuchungen ein Depot sind
erforderlich. Neue unbekannte finanzielle Zeilen werden abgewiesen.

Die Referenzen verwenden extrahierten Text. Mit registriertem Adapter
sind die Originalausgaben erneut ausführbar.

```sh
python3 tools/oracle/run-pdf.py kfintech reference/kfintech/*.txt
```
