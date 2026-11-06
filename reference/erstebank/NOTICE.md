The 61 original texts are byte-for-byte copies from
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/erstebank/`
in Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`.
They are available under the Eclipse Public License 1.0. The license text is in
`../importers/LICENSE-PP.txt`. The authors are Andreas Buchen and the
Portfolio Performance contributors.

`synthetic-kauf-ohne-kest.txt` derives a fund purchase confirmation with a
reconciled EUR total and no separate KESt refund from `Kauf16.txt`.

`synthetic-kauf-fx-ausgeglichen.txt` derives a USD purchase with consistent
rounded foreign currency and EUR values from `Kauf09.txt`.

`synthetic-dividende-gebuehr-klein.txt` and `synthetic-dividende-gebuehr.txt`
combine the printed payment commission and currency conversion commission
from `Dividende04.txt` and `Dividende17.txt` into one fee. The net amounts are
unchanged. All four derivatives count separately.
