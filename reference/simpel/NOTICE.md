# Simpel S.A.

Die vier öffentlichen Textbelege stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/simpel/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0.
Die Lizenz liegt unter [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

Die Originaldateien mit Endung `.pp-0.90.0.json` stammen aus Läufen mit
dem installierten JAR und `SimpelPDFExtractor`. Der synthetische Beleg
unter `probes/` ergänzt den Fall einer schweizerischen Tausendergruppierung.

Geprüft sind zwei Ausschüttungen, ein Kauf und ein Verkauf in EUR. Die
Ausschüttungen nennen keine Stückzahl. Der Parser bildet wie das Original
den Quotienten aus Brutto und Betrag pro Anteil und rundet auf acht
Nachkommastellen. Eine separate Fondsabrechnung dokumentiert gegebenenfalls
die Wiederanlage. Verknüpfte Konto-/Depotbuchungen, Notizen, Steuern und
XML-Rundläufe sind geprüft.

Mit registriertem Adapter sind die Originalausgaben erneut ausführbar.

```sh
python3 tools/oracle/run-pdf.py simpel reference/simpel/*.txt
python3 tools/oracle/run-pdf.py simpel reference/simpel/probes/*.txt
```
