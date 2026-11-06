# Herkunft der HTML-Kursreferenzen

Die drei vollständigen HTML-Beispiele in `html-table-fixtures.json` stammen unverändert aus den öffentlichen Portfolio-Performance-Tests:

- `HTMLTableQuoteFeedHistoricalSample.html`
- `HTMLTableQuoteFeedHistoricalSample2.html`
- `HTMLTableQuoteFeedNonHistoricalSample.html`

Quelle: https://github.com/portfolio-performance/portfolio/tree/789cbb149c2d891d9c353dbac467a15f91e5890b/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/online/impl

Lizenz: Eclipse Public License 1.0, enthalten in der `LICENSE` im Repository-Hauptverzeichnis. Ursprüngliche Copyright-Hinweise bleiben anwendbar. SHA256 und Commit stehen bei jedem Originalbeispiel in der Fixture-Datei. Die übrigen 38 Fälle sind eigens erzeugte synthetische Eingaben; keine privaten Portfolio-URLs oder Inhalte sind enthalten.

Die Oracle ruft ausschließlich den unveränderten Original-HTML-Parser aus dem installierten PP-0.90.0-JAR auf. Netzwerkabrufe sind für diese Referenzen deaktiviert. Tagesabhängige Zeit-ohne-Datum-Fälle werden mit dem dokumentierten Ausführungstag verglichen. Native Abweichungen und Prüfgrenzen stehen in `native-html-table.comparison.json`.
