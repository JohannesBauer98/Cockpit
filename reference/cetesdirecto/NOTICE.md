# Cetesdirecto

Der öffentliche Textbeleg stammt bytegleich aus Portfolio Performance
0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, unter
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/cetesdirecto/`.
Es gilt die [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

`original.pp-0.90.0.json` zeigt den unveränderten Originalvergleich. Der
geprüfte Auszug weist in der Buchungstabelle und im Glossar aus, dass
COMPSI ein Kauf von Anteilen des BONDDIA-Liquiditätsfonds ist. Die
Originalversion bucht diese Belastungen als Ausschüttungen. Außerdem
liest sie das Tausendertrennzeichen in Stückzahlen als Dezimalzeichen,
den laufenden Saldo als Steuer und die wechselnde Buchungsreferenz als
Wertpapierkennung.

`corrected.upstream.json` vergleicht denselben Text mit der
[Upstream-Korrektur #6175](https://github.com/portfolio-performance/portfolio/pull/6175).
Der zum genannten Blob gehörende Extractor wurde separat mit ECJ gegen
das gepinnte 0.90.0-JAR kompiliert und mit dem Oracle ausgeführt. Eine
temporäre lokale Kopie des JARs ohne Signaturdateien ermöglichte es,
den separat kompilierten Extractor vorzuladen. Das installierte JAR
diente unverändert dem Vergleich mit der Originalversion.

Der native Import vergleicht außerdem jeden laufenden MXN-Saldo und
ordnet Steuerbelastungen über Folio, Datum und Emittentenserie zu. Die
zwölf Wertpapierbewegungen und ihre Gegenbuchungen ergeben den
ausgewiesenen Kassenanstieg von 0,52 MXN. Andere Buchungsarten sperren
den Auszug.
