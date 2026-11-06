# Liberty Vorsorge AG

Die zehn Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/libertyvorsorgeag/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Geprüft sind drei Käufe, vier Verkäufe einschließlich Rücknahme, zwei Ausschüttungen und ein Kapitalgewinn. Der Kapitalgewinn wird wie im Original als Dividendenbuchung erfasst. Die Prüfung vergleicht auch Valoren, Ex-Daten, Fremdwährungsbeträge, Abgaben, Gegenbuchungen und zwei Originalfälle mit bereits in CHF geführten Wertpapieren.

Zwei Belege enthalten zusätzliche Leerzeichen innerhalb von Wörtern, Währungscodes und Kennungen. Die strukturierte Auswertung verarbeitet diese Felder auch in der fragmentierten Form. Die im Original verwendete Darstellung der Wertpapiernamen bleibt erhalten. Bei FX-Verkäufen prüft der Parser den gedruckten Netto-Umrechnungskurs nach Abzug der Fremdwährungskosten. Der Vergleich prüft die einzelnen Brutto-, Steuer- und Gebühreneinheiten mit ihrer jeweiligen Rundung.
