# Ford Money

`fixtures/Kontoauszug01.txt` ist eine bytegetreue Kopie des öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Er stammt aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/fordmoney/` und steht unter der beiliegenden EPL-1.0. `KontoauszugKirchensteuer.synthetic.txt` ist ein davon abgeleiteter Prüfbeleg mit zusätzlicher Kirchensteuer.

Die Sollwerte stammen aus dem installierten PP-0.90.0-JAR. Der Vergleich erfasst Gutschrift, Überweisung und eine Zinsbuchung mit geordneten Steueranteilen. Der Parser gleicht den Zinsabschluss mit seinen Zins- und Steuerbuchungszeilen ab. Die Anfangs- und Endsalden des öffentlichen Beispiels sind aufgrund ihrer Abweichung kein Vergleichsmaßstab.
