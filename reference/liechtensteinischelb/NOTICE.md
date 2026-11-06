# Liechtensteinische Landesbank AG

Die 21 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/liechtensteinischelb/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Der native Vergleich bestätigt 19 Buchungen aus 17 öffentlichen Belegen. Geprüft sind sechs Käufe und vier Verkäufe, vier Ertragsabrechnungen und drei vollständige Kontoauszüge. Die Varianten umfassen prozentnotierte Anleihen mit Marchzinsen, Steuern und Gebühren, inverse und je 100 Fremdwährungseinheiten quotierte Wechselkurse, Ex-Daten, Valorenkennungen, Callgeldzinsen und Kontoüberträge. Marchzinsen gehen wie im Original in den Zahlbetrag und die Notiz ein. Bei einem bereits per ISIN zugeordneten Wertpapier bleibt eine vorhandene deutsche WKN erhalten.

Vier öffentliche Belege erzeugen keine Buchungen.

- `Depoteingang01.txt` enthält keinen Einlieferungswert. Auch das Original verlangt dessen manuelle Ergänzung.
- `VerkaufStorno01.txt` erfordert eine Zuordnung zur ursprünglichen Buchung. Das Original meldet einen Storno-Fehler.
- `Festgeld01.txt` wird wie im Original mit Betrag, Datum, Währung und Begründung als übersprungen ausgewiesen.
- `Depotauszug01.txt` enthält nicht eindeutig zuordenbare Wertpapierbewegungen und widersprüchliche gedruckte Salden. Das Original liefert aus diesem Auszug nur die Einzahlung.

Die abgeleitete Variante `variants/DepotauszugGutschrift.txt` übernimmt Saldovortrag und Einzahlung aus dem öffentlichen Depotauszug und ergänzt einen dazu passenden Schlussstand. Für diese Variante bestätigt das Original-JAR dieselbe Einzahlung.
