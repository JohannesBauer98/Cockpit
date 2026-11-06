# DEGIRO-Referenzbelege

Die 79 Textdateien unter `fixtures/` stammen unverändert aus
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/degiro/`
von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`.
Sie stehen unter Eclipse Public License 1.0. Der Lizenztext liegt unter
`../importers/LICENSE-PP.txt`. Die Autoren sind Andreas Buchen und die Mitwirkenden
von Portfolio Performance.

Die Oracle führt den unveränderten Original-Extractor aus dem installierten
JAR aus. Das Skript prüft die SHA-256-Werte von Original-JAR und Eclipse-Compiler.
In einem Checkout mit lokal bereitgestelltem ECJ lässt sich der Vergleich mit
`python3 reference/degiro/oracle/run-degiro-pdf.py` reproduzieren. Das Skript
vergleicht öffentliche Textbelege mit UTF-8-Ersatz für ungültige Bytefolgen.
Es startet keine grafische Anwendung. Die Hashes in der Ausgabe beziehen sich
auf die unveränderten Quelldateien.

Die Swift-Prüfung vergleicht die öffentliche PDF-Textvorschau mit diesen Werten.
Sie prüft Konten und Depots, die Buchungsverknüpfungen, die Reihenfolge der
Betragskomponenten und den XML-Rundlauf. Für vier ADR-/GDR-Gebührenbuchungen
übernimmt Vermögen den gedruckten Wertpapiernamen. PP liefert dort einen leeren
Namen. Die betroffenen Beträge und Wertpapierkennungen stimmen überein.
