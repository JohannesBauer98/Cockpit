# DZ BANK Group

The 42 original texts were copied byte for byte from the public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`, under `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/dzbankgruppe/`. Andreas Buchen and the Portfolio Performance contributors hold copyright. The fixtures are covered by the [Eclipse Public License 1.0](../importers/LICENSE-PP.txt).

Three separately identified probes were derived from the public original texts.

- `synthetic-kauf-ausgeglichen.txt` adjusts the trade value and net amount in `Kauf05.txt` to match the execution price, share count, and costs.
- `synthetic-verkauf-ein-konto.txt` uses the same fictional account number in both booking sections of `Verkauf01.txt`.
- `synthetic-union-ein-konto.txt` adds an end marker to the two available pages of `Umsatzuebersicht17.txt` and uses the same fictional IBAN for all withdrawals.

The derived cases are counted separately in the JAR reference.

The two sale statements with a separate tax refund can use explicitly selected secondary cash destinations under **Additional accounts from PDFs**. The refund's printed account is mapped to the selected EUR counterpart. Both sale sides keep the primary account, and all three bookings form one preview selection group.
