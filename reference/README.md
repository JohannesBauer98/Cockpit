# Reference cases and evidence

Public and synthetic verification work packages live under `cases/<domain>/<case-id>/`. Every folder has a `case.json` manifest listing its owner, registered suite, input files, primary oracle and comparison where available, logical artifact keys, preserved source labels and SHA-256 checksums. The baseline remains the pinned PP release, the revision recorded in `tools/oracle/upstream.json`.

`synthetic.xml` stays at this level as the public example entry point for local checks and CI. [Importer attribution](IMPORTERS-NOTICE.md) and [HTML attribution](HTML-NOTICE.md) cover the public fixtures. Bank-specific notices and licenses move with their corpora. Fixture bytes, source-language labels and historical JSON provenance remain unchanged.

Cases marked `historical` retain their artifact's recorded scope; they do not assert that a new verification ran. Some cases contain shared inputs or historical evidence without an oracle. Check the manifest and recorded scope before using one as a new work package.

```sh
python3 tools/generate-reference-catalog.py --check
python3 tools/new.py case payments/example --module core --suite core.paymentsboundary
```

New checks use `ReferenceCase(id:)` and logical artifact keys. The generated catalog also resolves upstream labels stored in existing PP output through manifest aliases. Independent Python runners use `tools/reference_cases.py`. Regenerate catalogs after adding a case; update checksums deliberately when regenerating oracle output.

The reviewed one-time relocation is recorded in `factory/reference-layout.json`; `tools/migrate-reference.py --verify` verifies every moved artifact against the original Git snapshot. Keep real portfolios, SQLite files and private oracle output under `.local`.
