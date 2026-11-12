# Verification

The baseline is Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. The independent oracle executes the installed original JAR. The [reference directory](../src/reference/README.md) contains recorded comparisons and their scope.

## Check layers

```mermaid
flowchart TD
    Question{"Need expected PP values?"}
    Question -->|Yes| Oracle["Pinned PP JAR<br/>Independent reference values"]
    Question -->|Checking Cockpit| Check{"What layer?"}
    Check -->|Rules, adapters or storage| Native["Native assertions"]
    Check -->|Reports or app state| Headless["Headless view checks"]
    Check -->|Real interaction| Interaction{"Automated iPhone scenario?"}
    Interaction -->|Yes| Simulator["iPhone simulator UI suite"]
    Interaction -->|Manual workflow or layout| Smoke["Visible smoke test<br/>Record device and actions"]
```

The [CI guide](../.github/WORKFLOWS.md#pull-requests) explains how changed paths
select jobs. See [Development](DEVELOPMENT.md#native-ci-and-platform-selection) for
scope and commands. A filtered check does not establish release verification.

| Layer | Command or evidence | Scope |
| --- | --- | --- |
| Native assertions | `python3 tools/check-native.py` | Domain calculations, input and output, SQLite, market data, and OAuth protocol behavior |
| Headless views | `python3 tests/macOS/ViewChecks/check.py` | View data, report construction, and selected app-state workflows with an injected SQLite database |
| Development checks | `python3 tools/dev.py check --affected` | All native domain suites when affected and all Mac view suites when Mac is affected, plus Python tooling tests; no app packaging |
| Feature completion | `python3 tools/dev.py verify` | Uses the CI platform plan to run the Mac debug integration gate, iPhone simulator and device verification, or both. Python tooling runs in every scope. |
| Mac visible smoke test | `python3 tools/dev.py verify --open` | Runs an isolated Mac smoke session when macOS is in scope; press Enter after exercising the workflows to quit the test instance |
| iPhone SDK builds | `python3 tools/build-phone.py` and `python3 tools/build-phone.py --sdk iphoneos` | Unsigned simulator and device builds, including the iPhone-only device-family assertion |
| iPhone UI suite | `python3 tools/test-phone.py --create` | Run real interactions across two disposable simulators with the bundled public XML; per-simulator XCTest results record executed scenarios |
| iPhone visible smoke test | Run the shared `CockpitPhone` scheme on a dedicated iPhone simulator | Touch flows, layout, and platform integration actually exercised using a separate synthetic database |
| Release tooling | `python3 -m unittest discover -s tools -p 'test_native_release.py'` | Check summary validation, verification inputs, and PDF corpus counts |
| Release candidate | `python3 tools/release-native.py` | The native assertions in debug and release, headless views, release tooling tests, an app build, and code signature |
| Original comparison | `tools/oracle/` and `src/reference/` | The exact inputs, fields, and behaviors recorded per case |

The checks use `src/reference/synthetic.xml` locally and in CI. Set `COCKPIT_EXAMPLE_XML` to check another PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands. The IO and persistence checks validate round-trip and reopen behavior. Use `PP_CHECK_MODULES` for a subset. The output includes the count for each module and shows zero for unselected modules.

Use exact decimal or scaled-integer comparisons for money, shares, and quotes. Use the tolerances documented in each check for IRR, TWR, and other derived values. For a new finance rule, generate the expected result independently with the original PP behavior before comparing native output.

## Reproduce original comparisons

The oracle expects the pinned upstream source at `work/pp-0.90.0`, the installed PP 0.90.0 application, and a pinned ECJ compiler for the Java harness. See the [oracle tools](../tools/oracle) and the reference files for the input, JAR, compiler, harness hashes, and recorded execution time.

```sh
python3 tools/oracle/run.py src/reference/synthetic.xml 2025-06-30 2024-12-31
python3 tools/oracle/run-pdf.py comdirect src/reference/cases/pdf/comdirect/comdirect-Dividende11.txt
python3 tools/oracle/run-quotes.py --provider PROVIDER_LATEST src/reference/cases/market/latest-provider-fixtures/latest-provider-fixtures.json
```

For the large PDF comparison, run `python3 tools/oracle/regenerate-corpus.py` after setting up the oracle. Then run `PP_CHECK_MODULES=io PP_PDF_CORPUS=1 python3 tools/check-native.py`. It compares the selected corpus against the original values cached under `.local/oracle/` and protects each previously accepted file against regression. Financial bookings and explicit skips count separately. See [Import coverage and boundaries](IMPORT_GAPS.md) for the corpus scope.

Keep private portfolios, provider credentials, raw logs with private data, and generated SQLite files outside Git. Store local material under `.local`, temporary analysis under `work/experiments/<topic>/`, and run output under `work/runs/<date>-<topic>/`. See [workspace storage](DEVELOPMENT.md#workspace-storage) for retention and cleanup.

## Compare a new Portfolio Performance release

Keep the pinned source and JAR. Place the source checkout or verified archive for the candidate release under `work/`, and its installed plug-ins in a separate location. Record the full release commit and SHA-256 of its core JAR. Use the candidate's Java runtime via `JAVA_HOME` if its installation layout differs. Use `--baseline-plugins` if the pinned app is installed outside `/Applications`.

```sh
python3 tools/oracle/regenerate-corpus.py
python3 tools/oracle/compare-import-release.py \
  --candidate-source "$pp_candidate_source" \
  --candidate-version "$pp_candidate_version" \
  --candidate-commit "$pp_candidate_commit" \
  --candidate-plugins "$pp_candidate_plugins" \
  --candidate-jar-sha256 "$pp_candidate_sha256"
```

The command writes `.local/oracle/import-release-delta.json`. It reruns the candidate PDF extractors on the exact pinned corpus bytes and records changed transactions, skips and errors. The full run also compares the pinned and candidate JARs on four transaction CSV exchange-rate matrices, including the purchase pairs used by holdings imports, and selected IB Flex fixtures. The report inventories new, removed and changed upstream PDF and Flex fixtures, registry entries, and PDF, CSV, Flex and XML import source files. New fixture bytes and new adapters require separate qualification. Use `--bank` to run only the selected PDF banks while working on one parser. A failed extractor run makes the command fail and remains visible in the report.

The comparison does not modify the baseline or enable an importer. Review each changed booking against the printed document, add independent reference data and native checks for accepted variants, and keep changes to the baseline explicit. For CSV, Flex and XML behavior outside the report, run the matching oracle before accepting changes.

## Read the recorded evidence

[The native checkpoint](../src/reference/cases/evidence/checkpoint/native-checkpoint.json) records the inputs, counts, source and binary hashes, and signature result for a particular release run. Each linked comparison preserves its own execution date, source, and scope. Live-provider and visible checks retained from earlier builds are historical evidence.

- The XML checks cover reference graphs, unknown metadata, comments, typed attributes, chart profiles, quote details, and legacy hydration. The [compressed database round trip](../src/reference/cases/xml/compressed-roundtrip/native-compressed-roundtrip.comparison.json) compared seven report sections with the original JAR.
- The [PDF comparison](../src/reference/cases/evidence/pdf-corpus/native-pdf-corpus.comparison.json) records each accepted, skipped, or protected statement. CSV comparisons exercise the original extractor stage and selected native preview and commit paths. The original CSV file dialog and tokenizer are outside that coverage.
- The provider comparisons distinguish parser fixtures and simulated HTTP transport from authenticated live requests. Local OAuth tests exercise loopback, state, refresh, cancellation, and races. Browser login and the interactive Keychain flow require a separate check.
- GUI evidence should identify the tested build, input, and steps. A screenshot or headless view check covers only the layout or behavior it actually exercises. Record the exact interactions separately from the release check counts.

See the [November 2026 Mac verification record](../src/reference/history/mac-verification-2026-11.md) for the rename and dated import checks.

Historical comparisons can cite `.local/evidence/historical/work/` for logs moved out of the scratch directory. These are the original bytes from the recorded run, not newly generated evidence. Their hashes and execution dates remain unchanged; the files stay local and are not included in source archives.
