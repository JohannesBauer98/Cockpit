# Reference cases and evidence

Public and synthetic verification work packages live under `src/reference/cases/<domain>/<case-id>/`. Every folder has a `case.json` manifest listing its owner, registered suite, input files, primary oracle and comparison where available, logical artifact keys, preserved source labels and SHA-256 checksums. The baseline remains the pinned PP release, the revision recorded in `tools/oracle/upstream.json`.

`synthetic.xml` stays at this level as the public example entry point for local checks and CI. [Importer attribution](IMPORTERS-NOTICE.md) and [HTML attribution](HTML-NOTICE.md) cover the public fixtures. Bank-specific notices and licenses move with their corpora. Fixture bytes, source-language labels and historical JSON provenance remain unchanged. Historical `reference/` labels still resolve through the Python and Swift loaders; current filesystem paths start with `src/reference/`.

Cases marked `historical` retain their artifact's recorded scope; they do not assert that a new verification ran. Some cases contain shared inputs or historical evidence without an oracle. Check the manifest and recorded scope before using one as a new work package.

Historical narratives are kept separately from executable cases: [Factory
restructuring](history/factory-restructuring-2026-11.md), [Mac verification](history/mac-verification-2026-11.md)
and [Mac/iPhone workflow verification](history/iphone-workflow-verification-2026-11.md).
Their counts, dates and tested scope describe the original runs.

| Case domains | Contents |
| --- | --- |
| `performance`, `payments`, `rebalancing`, `scopes`, `fx`, `transfers` | Financial calculations and portfolio scopes |
| `pdf`, `csv`, `flex`, `xml`, `imports` | Format-specific inputs, original results, and protected cases |
| `market`, `dividends` | Provider responses and dividend behavior |
| `dashboards`, `planning` | Dashboard and investment-plan cases |
| `evidence` | Recorded integrated runs and historical workflow evidence |

Each case keeps its input bytes, independent expectations, comparison scope, and attribution together. Executable oracle sources belong to [tools/oracle](../../tools/oracle/); historical bank-specific harnesses and runners now live in `tools/oracle/banks/<bank>/`.

Forty legacy Trade Republic copies have been removed: 36 small-corpus inputs and four protected inputs now resolve to the byte-identical files in [the complete corpus](cases/pdf/traderepublic-complete/fixtures/). Their original oracle labels and rejection scenarios remain available through manifest aliases. Distinct upstream inventory entries are retained even when their bytes happen to match. New direct references should use the complete case's logical input keys.

```sh
python3 tools/generate-reference-catalog.py --check
python3 tools/new.py case payments/example --module core --suite core.paymentsboundary
```

New checks use `ReferenceCase(id:)` and logical artifact keys. The generated catalog also resolves upstream labels stored in existing PP output through manifest aliases. Independent Python runners use `tools/reference_cases.py`. Regenerate catalogs after adding a case; update checksums deliberately when regenerating oracle output.

The reviewed relocation is recorded in `factory/reference-layout.json`; `tools/migrate-reference.py --verify` checks destinations against the original Git snapshot. The two relocated Python bank runners have explicitly pinned source and target hashes because their repository and input roots changed. All fixture, expectation, comparison, and Java harness bytes remain unchanged. Historical commands inside preserved artifacts describe their original checkout; current bank runner commands are documented in [the oracle guide](../../tools/oracle/README.md).

Changes to paths, manifests, or tools invalidate previous release verification inputs. The existing checkpoint remains evidence of its recorded tree until a new successful release run replaces it; reorganizing files does not constitute a new verification run. Keep raw logs and intermediate output under `.local/`, and publish only selected evidence. Keep real portfolios, SQLite files and private oracle output under `.local`.
