# Verification

The baseline is Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. The independent oracle executes the installed original JAR. The [feature inventory](../factory/features.json) records which cases have evidence, which implementations are partial, and which variants are still open.

## Check layers

| Layer | Command or evidence | Scope |
| --- | --- | --- |
| Native assertions | `python3 tools/check-native.py` | Domain calculations, input and output, SQLite, market data, and OAuth protocol behavior |
| Headless views | `python3 native/UITests/check.py` | View data, report construction, and selected app-state workflows with an injected SQLite database |
| Factory | `python3 tools/factory.py check` | Feature and task schema, dependency graph, and evidence requirements |
| Release candidate | `python3 tools/release-native.py` | The native assertions in debug and release, headless views, factory tests, an app build, and code signature |
| Visible smoke test | App build with a fresh SQLite file under `.local` | The windows and controls actually exercised |
| Original comparison | `tools/oracle/` and `reference/` | The exact inputs, fields, and behaviors recorded per case |

For local portfolio checks, run `python3 tools/prepare-example.py` to stage `.local/fixtures/Vermoegen_Example.xml`. For CI or a checkout with public test data, use `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml`. The IO and persistence checks validate round-trip and reopen behavior. Use `PP_CHECK_MODULES` for a subset. The output includes the count for each module and shows zero for unselected modules.

Use exact decimal or scaled-integer comparisons for money, shares, and quotes. Use the tolerances documented in each check for IRR, TWR, and other derived values. For a new finance rule, generate the expected result independently with the original PP behavior before comparing native output.

## Reproduce original comparisons

The oracle expects the pinned upstream source at `work/pp-0.90.0`, the installed PP 0.90.0 application, and a pinned ECJ compiler for the Java harness. See the [oracle tools](../tools/oracle/) and the reference files for the input, JAR, compiler, harness hashes, and recorded execution time.

```sh
python3 tools/oracle/run.py reference/synthetic.xml 2025-06-30 2024-12-31
python3 tools/oracle/run-pdf.py comdirect reference/importers/comdirect-Dividende11.txt
python3 tools/oracle/run-quotes.py --provider PROVIDER_LATEST reference/latest-provider-fixtures.json
```

For the large PDF comparison, run `python3 tools/oracle/regenerate-corpus.py` after setting up the oracle. Then run `PP_CHECK_MODULES=io PP_PDF_CORPUS=1 python3 tools/check-native.py`. It compares the selected corpus against the original values cached under `.local/oracle/` and protects each previously accepted file against regression. Financial bookings and explicit skips count separately. See [Import coverage and boundaries](IMPORT_GAPS.md) for the corpus scope.

Keep private portfolios, provider credentials, raw logs with private data, and generated SQLite files outside Git. Store local material under `.local` and temporary analysis under `work`.

## Read the recorded evidence

[The native checkpoint](../reference/native-checkpoint.json) records the inputs, counts, source and binary hashes, and signature result for a particular release run. Each linked comparison preserves its own execution date, source, and scope. Live-provider and visible checks retained from earlier builds are historical evidence.

- The XML checks cover reference graphs, unknown metadata, comments, typed attributes, chart profiles, quote details, and legacy hydration. The [compressed database round trip](../reference/native-compressed-roundtrip.comparison.json) compared seven report sections with the original JAR.
- The [PDF comparison](../reference/native-pdf-corpus.comparison.json) records each accepted, skipped, or protected statement. CSV comparisons exercise the original extractor stage and selected native preview and commit paths. The original CSV file dialog and tokenizer are outside that coverage.
- The provider comparisons distinguish parser fixtures and simulated HTTP transport from authenticated live requests. Local OAuth tests exercise loopback, state, refresh, cancellation, and races. Browser login and the interactive Keychain flow require a separate check.
- GUI evidence should identify the tested build, input, and steps. A screenshot or headless view check covers only the layout or behavior it actually exercises. Record the exact interactions separately from the release check counts.

Git history preserves the old per-iteration reports and test handouts. Add current evidence to the relevant reference and factory entries so that future implementations can find the decision and its limits together.
