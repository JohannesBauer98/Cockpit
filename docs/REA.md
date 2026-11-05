# REA: ausgeführte statische Analyse

REA **6.8.0** wurde tatsächlich lokal und isoliert mit **Node 24.22.1** unter `.local/tools` ausgeführt. Die ursprünglich vorhandene Node-Version 26.4.0 erfüllt die REA-Anforderung `^22.23.4 || ^24.22.1 || >=26.12.1` nicht. Die native App benötigt weder REA noch Node.

Ausgeführte Befehle: `doctor --target /Applications/PortfolioPerformance.app`, `inspect-artifact` mit vollständigem Evidence-Bundle, `inspect-plist` und `import-reference-source` mit Zusammenfassung. Ergebnisse liegen privat unter `.local/rea`.

Die statische App-Analyse inventarisierte 1.872 Dateien und 232 Verzeichnisse; der Evidenzgraph umfasst 1.796 Knoten. Es wurden keine Integritätswidersprüche gemeldet. Das Source-Inventar enthält 734 gehashte Dateien. Diese Aussagen beschreiben statische Inventare, keine Laufzeit- oder Finanzparität.

Praktischer Nutzen: Die Source-Provenienz machte sichtbar, dass der allgemeine Checkout auf Commit `2f19574afea2c6258ac64d2714d62c87365ecf1d` stand, während das Referenztag 0.90.0 auf `789cbb149c2d891d9c353dbac467a15f91e5890b` zeigt. Für weitere native Ports wurde deshalb ein separates unveränderliches Tag-Archiv unter `work/pp-0.90.0` angelegt. Die zuvor untersuchten drei Bankparser, ihr Registrierungsinventar und die PDF-Fixtures haben zwischen diesen Ständen keine Unterschiede; die Original-Oracle nutzte durchgehend das installierte 0.90.0-JAR.

`doctor` endet absichtlich nicht mit einem pauschalen grünen Gesamtstatus: optionale Hopper-/Ghidra-/IDA-/JADX-/Kuna-Engines sowie Agentregistrierungen sind nicht eingerichtet. Die genannten statischen Operationen funktionieren ohne diese Engines. Es wurden keine globalen Agentkonfigurationen geändert. Die tatsächlichen Finanz- und Parservergleiche liefert ergänzend die Original-Java-Oracle.
