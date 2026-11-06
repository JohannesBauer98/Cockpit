# Alpac Capital

Die zwei Textbelege sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/alpaccapital/` und stehen unter der beiliegenden EPL-1.0.

Der Vergleich verwendet das installierte PP-0.90.0-JAR mit dem Originalextraktor `AlpacCapitalPDFExtractor`. Er deckt fünf Ausführungen von USD-Wertpapieren ab, einschließlich gebrochener Stückzahlen, Kauf, Verkauf und Provision. Die WKN enthält wie in PP die neunstellige US-Kennung CUSIP. Vermögen zeigt bei neuen Wertpapieren das Symbol als Namen an, wenn der Beleg keinen Namen liefert.

Widersprüchliche Buchungen, abweichende Kontowährungen, Stornos und nicht zugeordnete Einzelgebühren sperren den Import des Dokuments.
