# Liechtensteinische Landesbank AG

The 21 statement texts in `fixtures/` are byte-for-byte copies of public Portfolio Performance 0.90.0 tests at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. They come from `name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/liechtensteinischelb/` and are available under the accompanying EPL-1.0. The expected values come from the installed original JAR.

The native comparison confirms 19 bookings from 17 public statements. The checks cover six purchases, four sales, four income statements, and three complete account statements. The variants include percentage-quoted bonds with accrued interest, taxes, and fees, inverse exchange rates and rates quoted per 100 units of foreign currency, ex-dates, Valor identifiers, call deposit interest, and account transfers. As in the original, accrued interest contributes to the settlement amount and the note. A security already matched by ISIN retains its existing German WKN.

Four public statements produce no bookings.

- `Depoteingang01.txt` has no delivery value. The original also requires manual entry of that value.
- `VerkaufStorno01.txt` requires a match to the original booking. The original reports a reversal error.
- `Festgeld01.txt` is shown as skipped with the amount, date, currency, and reason, as in the original.
- `Depotauszug01.txt` contains ambiguous securities movements and conflicting printed balances. The original extracts only the deposit from this statement.

The derived variant `variants/DepotauszugGutschrift.txt` takes the opening balance and deposit from the public account statement and adds a matching closing balance. The original JAR confirms the same deposit for this variant.
