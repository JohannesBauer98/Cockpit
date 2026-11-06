# bank99 AG

Die beiden öffentlichen Textauszüge stammen bytegleich aus Portfolio
Performance 0.90.0 (`789cbb149c2d891d9c353dbac467a15f91e5890b`) unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bank99/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0.
Die Lizenz liegt unter [`../importers/LICENSE-PP.txt`](../importers/LICENSE-PP.txt).

Die Originaldateien mit Endung `.pp-0.90.0.json` stammen aus Läufen mit
dem installierten JAR und `Bank99PDFExtractor`. Der synthetische Auszug
unter `probes/` belegt die Zuordnung von Buchungstagen über den
Jahreswechsel und Zinsen mit Bonus ohne KESt.

Die Referenzen prüfen Einzahlungen, Auszahlungen, Zinsgutschriften,
IBAN-Notizen und die Steuer-Einheiten. Der native Import vergleicht
Einzelbuchungen mit den ausgewiesenen Soll- und Habensummen sowie
mit Anfangs- und Endsaldo. Der Prüfstand enthält extrahierten Text.

Mit registriertem Adapter lassen sich die Originalausgaben erneut erzeugen.

```sh
python3 tools/oracle/run-pdf.py bank99 reference/bank99/*.txt
python3 tools/oracle/run-pdf.py bank99 reference/bank99/probes/*.txt
```
