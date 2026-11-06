# Raiffeisenbank Bankgruppe

Die 49 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/raiffeisenbankgruppe/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Die native Prüfung vergleicht 41 öffentliche Belege mit 58 Originalbuchungen. Geprüft sind 16 Kauf- und Verkaufsabrechnungen einschließlich Fondszeichnungen und Rücknahmen, 17 Ertragsabrechnungen einschließlich Fondssteuerbelastungen, eine Schweizer Depotgebühr, zwei Depotauszüge und fünf saldierte EUR-Kontoauszüge. Bei Fremdwährung vergleicht sie den Bruttowert sowie die geordneten Gebühren- und Steuereinheiten. Bei Wertpapier- und Steuerbuchungen, die im Depotauszug nur als Sammelzeilen erscheinen, verweist die Vorschau wie beim Original auf die Einzelabrechnung.

Acht öffentliche Belege sind atomar gesperrt.

- `FreierErhalt01.txt`, `FreierErhalt02.txt` und `Umtausch01.txt` enthalten Storno, eine vom Original abgelehnte Depotbewegung oder einen Split. PP 0.90.0 gibt für diese Belege Fehler- beziehungsweise Überspringelemente aus.
- `Kontoauszug01.txt` enthält eine Dividende ohne eindeutig zuordenbares Wertpapier und einen gemischten Überziehungsabschluss.
- `Kontoauszug02.txt` und `Kontoauszug07.txt` lassen sich mit ihren gedruckten Anfangs- und Endsalden nicht vollständig abstimmen.
- `Kontoauszug08.txt` enthält die Seiten 1 und 4 eines vierseitigen Auszugs.
- `Kontoauszug09.txt` weist auf den zwei Seiten unterschiedliche Kontonummern aus.

Zusätzlich vergleichen zwei synthetische Varianten die Kartenumsätze und Steuererstattungen mit dem Original-JAR. Die Prüfung vereinheitlicht dafür die Seitenzählung beziehungsweise Kontonummer und lässt die Buchungszeilen unverändert.
