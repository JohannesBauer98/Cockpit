# Banco Bilbao Vizcaya Argentaria

Die sieben öffentlichen Belege sind bytegleiche Textkopien aus Portfolio
Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`,
unter `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/bancobilbaovizcayaargentaria/`.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Die verglichenen Layouts umfassen EUR-Fondszeichnung und -rücknahme,
USD-Dividenden mit EUR-Abrechnung einschließlich Nullauszahlung und
die Depotgebührenrechnung mit vier Positionen. Ein zusätzlicher
Originalvergleich verwendet ein bereits in EUR geführtes Wertpapier.

Die ursprünglichen Aktienabrechnungen werden wegen widersprüchlicher
Gebührensummen und Nettobeträge vollständig gesperrt. Der Kaufbetrag
1.854,38 EUR berücksichtigt die ausgewiesene Devisengebühr von 8,13 EUR
nicht. Beim Verkauf deckt die Gutschrift von 1.081,36 EUR nur 19,35 EUR
Kosten ab, obwohl 24,23 EUR ausgewiesen sind.

Die separat gekennzeichneten Varianten in `derived/` korrigieren beim
Kauf den Nettobetrag auf 1.862,51 EUR und beim Verkauf die nicht im
Netto enthaltene Devisengebühr sowie die Kostensumme. Beide Varianten
wurden erneut mit dem Original-JAR verglichen.
