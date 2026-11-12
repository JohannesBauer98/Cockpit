# Raisin Bank AG

The seven text statements are byte-for-byte copies from the PP 0.90.0 tag
(`789cbb149c2d891d9c353dbac467a15f91e5890b`) under
`name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/raisinbankag/`.
They were authored by Andreas Buchen and the Portfolio Performance contributors.
The applicable [Eclipse Public License 1.0](../importers/LICENSE-PP.txt) is included.

The original files ending in `.pp-0.90.0.json` come from a run with the installed
JAR and `RaisinBankAGPDFExtractor`. The results contain checksums for the inputs
and the oracle. The additional check `probes/VorabpauschaleOhneBelastung.txt`
sets the stated tax charge and its two components to zero in the first template.

The documented coverage includes two purchases, one sale, two distributions,
and two advance lump-sum tax statements. The foreign-currency distribution
comparison checks the gross amount, inverse rate, and order of the tax items.
For the same-currency distribution, the position value differs from the
separately stated gross amount by one cent. The booking follows the stated
gross amount and the net credit reconciled against it. Nonzero foreign
withholding tax and corrections are outside the supported scope.

Register the adapter to reproduce the original values.

```sh
python3 tools/oracle/run-pdf.py raisinbankag reference/raisinbankag/*.txt
python3 tools/oracle/run-pdf.py raisinbankag reference/raisinbankag/probes/*.txt
```
