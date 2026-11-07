The 21 original texts are byte-for-byte copies from
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/oldenburgischelandesbankag/`
in Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`.
They are available under the Eclipse Public License 1.0. The license text is in
`../importers/LICENSE-PP.txt`. The authors are Andreas Buchen and the
Portfolio Performance contributors.

`synthetic-kauf01-abgestimmt.txt` and `synthetic-dividende01-abgestimmt.txt`
each correct the per-share price so that the printed gross amount
reconciles with the share quantity. `synthetic-kauf02-abgestimmt.txt` and
`synthetic-kauf03-abgestimmt.txt` recalculate the gross and net amounts
using the printed quantities, prices, and fees. All four derivatives
count separately.
