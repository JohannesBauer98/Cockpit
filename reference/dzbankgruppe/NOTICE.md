Die 42 Originaltexte stammen bytegleich aus
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/dzbankgruppe/`
von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`.
Sie stehen unter Eclipse Public License 1.0. Der Lizenztext steht in
`../importers/LICENSE-PP.txt`. Die Autoren sind Andreas Buchen und die
Mitwirkenden von Portfolio Performance.

Drei getrennt ausgewiesene Testvarianten wurden aus den öffentlichen
Originaltexten abgeleitet.

- `synthetic-kauf-ausgeglichen.txt` korrigiert Kurswert und Nettobetrag
  aus `Kauf05.txt` auf die Beträge aus Ausführungskurs, Stückzahl und Kosten.
- `synthetic-verkauf-ein-konto.txt` verwendet in beiden Buchungsabschnitten
  von `Verkauf01.txt` dieselbe fiktive Kontonummer.
- `synthetic-union-ein-konto.txt` ergänzt für die zwei vorhandenen Seiten
  aus `Umsatzuebersicht17.txt` eine Abschlussgrenze und verwendet dieselbe
  fiktive IBAN für alle Auszahlungen.

Die abgeleiteten Fälle zählen gesondert in der JAR-Referenz.
