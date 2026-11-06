# Reference data and evidence

This directory contains public or synthetic inputs and the results of independent Portfolio Performance comparisons. The baseline is PP 0.90.0, commit `789cbb149c2d891d9c353dbac467a15f91e5890b`.

- `synthetic.xml` is the public example portfolio used by CI.
- `*.pp-0.90.0.json` captures original values. `native-*.comparison.json` describes the native comparison and its scope.
- `native-checkpoint.json` records a particular integrated verification run and keeps earlier evidence clearly attributable.
- Bank directories and [importers](importers/NOTICE.md) contain public fixture text, provenance notices, and per-bank comparison data. Source text and identifiers retain their original language and encoding.
- [HTML attribution](HTML-NOTICE.md) covers the public quote-feed examples.

Use [Verification](../docs/VERIFICATION.md) to reproduce checks and [the factory inventory](../factory/README.md) to find evidence for a feature. Keep genuine portfolios, database files, and private oracle output under `.local`.
