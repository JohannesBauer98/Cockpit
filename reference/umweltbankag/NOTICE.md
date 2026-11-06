# UmweltBank AG

Die drei Textbelege in `fixtures/` sind bytegetreue Kopien der öffentlichen Tests von Portfolio Performance 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Sie stammen aus `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/umweltbankag/` und stehen unter der beiliegenden EPL-1.0. Die Sollwerte stammen aus dem installierten Original-JAR.

Der Vergleich umfasst eine Kaufabrechnung mit Provision und den einseitigen Kontoauszug mit Dauerauftragsgutschrift und Wertpapierkauf. Die Variante `Kauf100ProzentOhneEntgelt.txt` entfernt das Entgelt und gleicht den Zahlbetrag an den belegten Kurswert abzüglich der Bonifikation an. `KontoauszugDauerauftragSoll.txt` ändert den Dauerauftrag in eine Sollbuchung, setzt ein abweichendes Wertstellungsdatum und korrigiert den Schlusssaldo. Beide Varianten stimmen mit dem Original-JAR überein.

Der Festpreiskauf `Kauf02.txt` enthält eine vollständig nachvollziehbare Abbuchung über 12.907,21 EUR. Das Original-JAR liefert 12.659,45 EUR und erfasst zusätzlich 247,76 EUR als Gebühreneinheit. Der Swift-Adapter sperrt den Beleg vollständig. Er sperrt auch unvollständige oder mehrseitige Kontoauszüge, unbekannte Buchungsarten und widersprüchliche Salden.
