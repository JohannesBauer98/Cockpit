# Weberbank Actiengesellschaft

Die acht öffentlichen Belegtexte stammen bytegleich aus dem Snapshot
von Portfolio Performance 0.90.0 unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/weberbank/`.
Urheber sind Andreas Buchen und die Mitwirkenden von Portfolio Performance.
Es gilt die Eclipse Public License 1.0. [Lizenz](../importers/LICENSE-PP.txt)

`original.pp-0.90.0.json` enthält die Ausgabe des installierten
`WeberbankPDFExtractor`. Verglichen wurden zehn Buchungen aus zwei
Käufen, zwei Verkäufen, vier Ertragsbelegen und zwei in den
Handelsabrechnungen enthaltenen Steuererstattungen. Der Vergleich
umfasst Stückzinsen, Anleihekupon, Währungsumrechnung nach EUR,
Quellensteuer, Ex-Tag und Abrechnungsreferenzen.

`existing-security.pp-0.90.0.json` enthält vier Originalvergleiche
mit bereits in EUR geführten Wertpapieren. Die beiden zusätzlich
abgeleiteten Prüffälle bestätigen die ersatzweise Übernahme der
anrechenbaren Quellensteuer und die Behandlung einer Belastung aus
einer steuerlichen Ausgleichrechnung. Die Belastung erzeugt im
Original keine Erstattungsbuchung. Vermögen zeigt für sie einen
Hinweis auf manuelle Erfassung.

Die Referenzen verwenden extrahierten Text. Weitere Beleglayouts sind
durch diese Prüfungen nicht belegt.

```sh
python3 tools/oracle/run-pdf.py weberbank reference/weberbank/*.txt
PP_PDF_SECURITY_ISIN=NO0010875230 PP_PDF_SECURITY_CURRENCY=EUR python3 tools/oracle/run-pdf.py weberbank reference/weberbank/Kauf02.txt
```
