# Findependent AG

Die 23 Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/findependentag/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Geprüft sind zwölf Käufe, drei Verkäufe, zwei Ertragsausschüttungen, drei Gutschriften einschließlich Willkommensbonus, zwei Gebührenbelastungen und eine Gebührenerstattung. Die Prüfung vergleicht auch CHF- und Fremdwährungsbeträge, Abgaben, Wechselkursaufschläge, Gegenbuchungen sowie neun Fälle mit bereits in CHF geführtem Wertpapier. Eine ausdrücklich ausgewiesene Nullgebühr bleibt wie im Original als Gebühreneinheit erhalten.

`variants/Kaufpaket01.txt` setzt die neun öffentlichen Seiten aus `Kauf03.txt` bis `Kauf11.txt` wieder zu einem Dokument zusammen. Die Original- und Swift-Parser liefern daraus dieselben neun Käufe. Die native Prüfung verlangt eine gemeinsame Portfolio- und Kontonummer und eine aufsteigende Seitennummerierung. Fehler in einer Seite sperren das gesamte Paket.
