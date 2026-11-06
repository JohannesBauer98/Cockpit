# Relai

`fixtures/Buy01.txt` ist eine bytegetreue Kopie des öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Der Beleg stammt aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/relai/` und steht unter der beiliegenden EPL-1.0. Die EUR-Datei mit Nullgebühr ist ein synthetisch abgeleiteter Prüfbeleg.

Die Sollwerte stammen aus dem installierten PP-0.90.0-JAR. Der Oracle-Runner setzt wie der Originaltest einen lokalen Bitcoin-Katalogeintrag ein. Er verwendet das originale CoinGecko-Modell und benötigt keine Netzabfrage.

Geprüft sind BTC-Käufe mit CHF- oder EUR-Betrag, geordneter Gebühr und CoinGecko-Metadaten. Verkäufe, Fremdwährungseinheiten und unklare Tabellenzeilen sperren die Übernahme.
