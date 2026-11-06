# Sunrise Securities GmbH

Die sieben Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/sunrise/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Der Vergleich umfasst sechs EUR-Käufe in zwei Abrechnungslayouts. Die Ausschüttungsanzeige ohne Auszahlung erzeugt wie im Original eine Dividendenbuchung und eine gleich hohe separate Steuerbuchung. Die Stückzahl folgt dem Quotienten aus Bruttoertrag und Ertrag je Anteil mit Rundung auf acht Nachkommastellen.

Die Variante `variants/AusschuettungMitAuszahlung.txt` ändert Stückertrag, KESt und Auszahlung des öffentlichen Belegs. Original-JAR und Swift erfassen die Auszahlung mit Steuereinheit und weisen den separaten Steuerblock als übersprungen aus. Der native Test prüft auch, dass widersprüchliche Beträge, Währungen oder Referenzen den Beleg vollständig sperren.
