# Quirin Privatbank AG

Die 30 öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/quirinbankag/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`QuirinBankAGPDFExtractor`. Die Swift-Prüfung vergleicht alle 120 Buchungen.

| Beleggruppe | Texte | Buchungen |
| --- | ---: | --- |
| Kauf und Verkauf | 10 | 10 Geschäfte und eine Steuergutschrift |
| Ertragsabrechnungen | 5 | 5 Ausschüttungen einschließlich Fremdwährung |
| Vorabpauschalen | 2 | 2 Steuerbelastungen |
| Kontoauszüge | 12 | 83 Einzahlungen, Auszahlungen, Gebühren, Rückvergütungen, Steuern, Steuergutschriften und Zinsen |
| Quartalsbericht | 1 | 19 Wertpapierumsätze |

Der Kontoauszug verweist für Wertpapierumsätze, wertpapierbezogene Steuern
und unbekannte Geldbewegungen auf Einzelabrechnungen oder manuelle Prüfung.
Die Vorschau weist auf Saldenabweichungen und mehrere Kontokennungen hin.
Im Quartalsbericht werden Trades ohne zusammengefasste Kosten übernommen.
Wenn die Spalte Gebühren/Steuern einen Betrag enthält, braucht der Umsatz
seine Einzelabrechnung. Ein aus dem Quartalsbericht abgeleiteter Prüffall
bestätigt dieses Verhalten zusätzlich im Original-JAR.

Zwei historische Kaufbelege behalten die Originalwerte für Nettobetrag
und Kosteneinheiten. Die Vorschau meldet die Abweichung bei den Gebühren
im einen Fall und die im Nettobetrag enthaltene Mehrwertsteuer im anderen.
Die Prüfungen verwenden extrahierten Text. Weitere PDF-Layouts sind durch
diese Referenzen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py quirinbankag reference/quirinbankag/*.txt
```
