# Arkéa Direct Bank

Die 17 öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/arkeadirectbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`ArkeaDirectBankPDFExtractor`. Verglichen wurden 32 Buchungen.

| Beleggruppe | Texte | Buchungen |
| --- | ---: | --- |
| Avis d’opérations und Bezugsergebnisse | 10 | 16 Käufe und Verkäufe einschließlich Teilausführungen, Bezugsrechten und Fondszeichnung |
| Ertragsabrechnungen | 3 | 3 Ausschüttungen |
| PEA-Liquiditätsauszug | 1 | 9 Einzahlungen und Regularisierungen |
| Finanztransaktionssteuer (TTF) | 3 | 4 Steuerbelastungen |

`batch.pp-0.90.0.json` enthält vier Originalvergleiche für gemeinsam
ausgewählte Handels- und TTF-Belege. Vermögen übernimmt die Steuer
bei eindeutiger Übereinstimmung von Wertpapier, Handelstag, Stückzahl,
Kontowährung und steuerpflichtigem Handelsbrutto. Die Herkunft verweist
auf beide Dateien. Fehlt eine Übereinstimmung, bleibt die Steuer als
Kontobuchung erhalten. Mehrdeutige Treffer bleiben getrennt und werden
in der Vorschau gemeldet.

Der PEA-Auszug verweist für Wertpapierumsätze und Steuerbuchungen auf die
jeweiligen Einzelabrechnungen. Der Import überprüft beide Buchungssummen
und meldet einen abweichenden Endsaldo. Die Referenzen belegen EUR und
verwenden extrahierten Text. Weitere PDF-Layouts und Fremdwährungen sind
durch diese Prüfungen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py arkeadirectbank reference/arkeadirectbank/*.txt
python3 tools/oracle/run-pdf.py arkeadirectbank --combine reference/arkeadirectbank/Achat07.txt reference/arkeadirectbank/AchatTaxesTreatment07.txt
```
