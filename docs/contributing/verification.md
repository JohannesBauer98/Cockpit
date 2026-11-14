# Verification

This is a reference for manual verification. Run these commands yourself or
explicitly ask the agent to execute the desired scope. Implementation and PR
creation do not require test runs, builds, screenshots, or an end-of-task
verification. See the [manual execution policy](development.md#manual-execution-policy).
Report checks that were not run as pending, without implying they passed.

The [upstream pin](../../tools/oracle/upstream.json) identifies the Portfolio Performance version, source revision and JAR used as the baseline. The independent oracle executes the installed original JAR. The [reference directory](../../src/reference/README.md) contains recorded comparisons and their scope.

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

A filtered check does not establish release verification.

| Layer | Command or evidence | Scope |
| --- | --- | --- |
| Source inspection | `python3 tools/dev.py inspect` | Feature declarations and source boundaries, compatibility signatures, guides, localization and generated registries; no SwiftPM evaluation |
| Native assertions | `python3 tools/check-native.py` | Domain calculations, input and output, SQLite, market data, and OAuth protocol behavior |
| Headless views | `python3 tests/macOS/ViewChecks/check.py` | View data, report construction, and selected app-state workflows with an injected SQLite database |
| Development checks | `python3 tools/dev.py check --affected` | All native domain suites when affected and all Mac view suites when Mac is affected, plus Python tooling tests; no app packaging |
| Manual app verification | `python3 tools/dev.py verify` | Uses the local platform plan to run the Mac debug integration gate, iPhone simulator and device verification, or both. Python tooling runs in every scope. |
| Mac visible smoke test | `python3 tools/dev.py verify --open` | Runs an isolated Mac smoke session when macOS is in scope; press Enter after exercising the workflows to quit the test instance |
| iPhone SDK builds | `python3 tools/build-phone.py` and `python3 tools/build-phone.py --sdk iphoneos` | Unsigned simulator and device builds, including the iPhone-only device-family assertion |
| iPhone UI suite | `python3 tools/test-phone.py --create` | Run real interactions across two disposable simulators with the bundled public XML; per-simulator XCTest results record executed scenarios |
| iPhone visible smoke test | Run the shared `CockpitPhone` scheme on a dedicated iPhone simulator | Touch flows, layout, and platform integration actually exercised using a separate synthetic database |
| Release tooling | `python3 -m unittest discover -s tests/Tooling -p 'test_native_release.py'` | Check summary validation, verification inputs, and PDF corpus counts |
| Release candidate | `python3 tools/release-native.py` | The native assertions in debug and release, headless views, release tooling tests, an app build, and code signature |
| Original comparison | `tools/oracle/` and `src/reference/` | The exact inputs, fields, and behaviors recorded per case |

The checks use `src/reference/fixtures/synthetic.xml` locally and in CI. Set `COCKPIT_EXAMPLE_XML` to check another PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands. The IO and persistence checks validate round-trip and reopen behavior. Use `PP_CHECK_MODULES` for a subset. The output includes the count for each module and shows zero for unselected modules.

Use exact decimal or scaled-integer comparisons for money, shares, and quotes. Use the tolerances documented in each check for IRR, TWR, and other derived values. For a new finance rule, generate the expected result independently with the original PP behavior before comparing native output.

## Select checks for a change

`check --affected` selects platforms from unstaged, staged and untracked edits. It runs all Mac view suites when Mac is affected. Native domain suites also run unless every relevant change is confined to known app code or Mac view checks. An empty diff runs both suites. Python tooling tests always run. Use `--affected --base origin/main` to plan committed branch changes instead. A failed planner stops the command. This check command does not create an app bundle or disk image.

`check --modules` accepts comma-separated `core`, `io`, `persistence`, `market`, `authentication`, and `private`. Combine it with `--views` or `--tooling` as needed. Plain `check` runs native checks using any existing selectors.

`verify` plans local platform checks and iPhone tests from staged, unstaged and untracked files.
Use `verify --base origin/main` for committed branch changes, or pass
repository-relative paths to check one change in a worktree with unrelated
edits. An empty diff checks both apps with the iPhone smoke tests; explicitly
exempt prose checks only the Python tooling. Use `--platform iphone` or
`--platform both` for a deliberate full iPhone run, or `--platform macos` to
verify only the Mac app.

| Affected code | Local verification |
| --- | --- |
| Mac only | All view language modes and the signed debug Mac build; native debug checks and local OAuth when domain checks are selected |
| iPhone only | Selected UI tests on one disposable iPhone simulator and an unsigned device build |
| Shared or both app targets | Both sets of checks and builds |

Python tooling tests run in each case. `verify` clears `PP_CHECK_MODULES`,
`PP_CHECK_SUITES` and `PP_VIEW_SUITES` so inherited filters cannot narrow
coverage. `--open` starts the same managed smoke session as `dev.py smoke`
after the checks pass when macOS is in scope. Press Enter in the terminal to
end the smoke test and quit its Cockpit instance. For iPhone-only changes,
it leaves the Mac app closed.

```sh
python3 tools/dev.py verify --open --base origin/main
python3 tools/dev.py verify src/iOS/CockpitPhoneUI/Features/Securities/PhoneHoldings.swift
```

`tools/affected-checks.py` selects the apps for local `dev.py` checks. Changes
under `src/macOS/` or `src/iOS/`, their tests and their dedicated tools select
the respective platform. Shared and unclassified files select both. Mac checks
include every view suite. Known app-only changes (`src/macOS/`,
`src/Shared/App/`, and `tests/macOS/`) omit the independent `PortfolioChecks`
executable, which has no dependency on those app targets. Domain code, fixtures,
shared test support, build configuration, and unknown paths retain all native
suites. Mixed changes take the union. Explicit full runs and releases retain
both suites. The [release workflow](../../.github/WORKFLOWS.md#start-a-release)
uses the full plan for new version tags but runs only its Mac checks; the
[manual iPhone workflow](../../.github/WORKFLOWS.md#run-the-iphone-checks-on-demand)
runs the iPhone suite and device build. Maintained Markdown guides and documentation
images can skip both builds; Python tooling tests still run. An empty diff
selects both apps. An invalid base fails planning. Both paths of a
rename count so that moving a file between platforms checks both.

The iPhone test plan combines the workflows selected by each changed path.
Keep the path rules and XCTest method names in `tools/affected-checks.py`
current when adding tests or moving a feature. Changes isolated to XCTest methods
select those methods. Changes to helpers, setup, or unmapped iPhone and shared
source paths select the full suite when their impact cannot be narrowed.
`iphone_test_reasons` maps each selected method to its paths and reasons.
`iphone_full_reasons` explains why `iphone_tests` is `null` (all methods).
Use `iphone_unmapped` to find gaps in workflow mappings. Tooling checks catch
stale method names, and the runner validates them against Xcode discovery.

```sh
python3 tools/affected-checks.py --base origin/main
python3 tools/affected-checks.py --full --platform iphone
python3 tools/affected-checks.py --full --package
PP_CHECK_SUITES=io.pdf.comdirect python3 tools/check-native.py
PP_VIEW_SUITES=imports.pdfimportreview python3 tests/macOS/ViewChecks/check.py
```

## Desktop feature boundaries

These are separate manual gates. A source inspection result cannot establish
that the evaluated package graph is valid or that Swift compiles.

| Gate | What it checks |
| --- | --- |
| `python3 tools/dev.py inspect` | Reads the literal `desktopFeatureDependencies` table and Swift sources. Checks that rows match discovered features, dependencies name known targets, direct local imports are declared, and only the named legacy consumers can declare `AppInterface`. Checks feature layout and source imports, `FeatureModel` declaration signatures against their snapshot, and the ban on app-source extensions of `FeatureModel`. It does not invoke SwiftPM. |
| `python3 tools/check-app-boundaries.py` | Checks source layout and feature declarations, then evaluates the manifest with `swift package dump-package`. Requires the evaluated feature dependencies to match the literal table. Checks peer and shell reachability, platform directions, and that `PortfolioChecks` cannot reach app code. Mac builds and view checks invoke this gate before compiling. It does not check the compatibility snapshot or exercise behavior. |

For localization entries whose key contains format arguments, source inspection
checks the key and translation as format templates. Write a literal percent as
`%%` in these templates. Plain text without format arguments can use `%` as usual.

For a requested Mac behavior check, pass the comma-separated suite names from
the [migration plan](../plans/architecture-readiness.md#next-migrations)
as `PP_VIEW_SUITES` to `python3 tests/macOS/ViewChecks/check.py`. For iPhone
scenarios, pass each selected method as `--only <method>` to
`python3 tools/test-phone.py --create`. Cover both platforms when shared
targets change unless the requested scope is narrower. Record any visible
workflow separately from headless checks.

In `view.shared.services`, controlled signals determine the order of asynchronous
operations. If an expected signal does not arrive within five seconds, the check
reports a failure with the waiting line number.

## How Mac verification builds

Each development step prints its elapsed time. SwiftPM still evaluates source changes on every build. Mac verification builds the selected products in one SwiftPM invocation: `MacAppBuild` links the app and view checks; `MacVerificationBuild` also links the domain checks. Neither aggregation target is part of a shipping app. The checks execute those freshly built binaries, then the packager assembles the debug app without a second compilation. A failed build or check stops the command. Standalone check commands still validate and build their own products.

The packager reuses an app only when input content, bundle content, permissions and code signature match; otherwise it assembles and signs a fresh staging bundle before replacing the old app. Removed resources disappear, and failed signing preserves the previous app. The tracked icon and one-build language runner described above remain in use.

```mermaid
flowchart LR
    Plan["Affected code"] --> Scope{"Domain checks needed?"}
    Scope -->|App only| App["MacAppBuild"]
    Scope -->|Shared, unknown or full| Full["MacVerificationBuild"]
    App --> Views["All view language modes"]
    Full --> Native["All native checks"]
    Native --> Views
    Views --> Bundle["Package the freshly built debug app"]
```

## Maintain checks and reference cases

Native suites implement `CheckSuite` in their owning check file. Add a unique dotted name and run `python3 tools/generate-check-registry.py`. View scenarios implement `ViewCheckSuite`; regenerate them with `python3 tools/generate-view-registry.py`. The runners reject stale registries and unknown or empty suite selections. Module registry filenames are unique because the Apple Swift build system emits localization sidecars by basename.

Reference cases live under `src/reference/cases/`. Use an existing case as a
guide when adding its manifest, fixture and registered suite. Run
`python3 tools/generate-reference-catalog.py --check` to validate the manifest
and hashes. Existing PP labels resolve through generated aliases; new checks
use logical case IDs and artifact keys.

PDF adapters live in `src/Shared/Importers/PDF`. Add the adapter, its check and
its reference case in their respective directories. Choose an unused dispatch
priority before the fallback. Regenerate the PDF registry, check registry and
reference catalog before running the focused suite. The `io.pdf.dispatch`
suite checks routing, allowed overlaps and input hashes. For a new layout,
compare the same input with the pinned original JAR. Check amounts, signs,
currencies, counterpart IDs and the full ordered fee, tax and FX units.
Exercise the changed previews, SQLite commits and undo, and XML round trips
before claiming support.

## Reproduce original comparisons

Retain the pinned source at `work/pp-0.90.0` using the [manual source setup](../../tools/oracle/README.md#retain-the-pinned-source). For an explicitly requested oracle run, also set up the original PP 0.90.0 plug-in JARs, Java and the pinned ECJ compiler. The source checkout and the runtime are separate inputs. See the [oracle guide](../../tools/oracle/README.md) and each reference result for the exact inputs, JAR, compiler, harness hashes and execution time.

```sh
python3 tools/oracle/run.py src/reference/fixtures/synthetic.xml 2025-06-30 2024-12-31
python3 tools/oracle/run-pdf.py comdirect src/reference/cases/pdf/comdirect/comdirect-Dividende11.txt
python3 tools/oracle/run-quotes.py --provider PROVIDER_LATEST src/reference/cases/market/latest-provider-fixtures/latest-provider-fixtures.json
```

For the large PDF comparison, run `python3 tools/oracle/regenerate-corpus.py` after setting up the oracle. Then run `PP_CHECK_MODULES=io PP_PDF_CORPUS=1 python3 tools/check-native.py`. It compares the selected corpus against the original values cached under `.local/oracle/` and protects each previously accepted file against regression. Financial bookings and explicit skips count separately. See [Import coverage and boundaries](../guides/import-formats.md) for the corpus scope.

Keep private portfolios, provider credentials, raw logs with private data, and generated SQLite files outside Git. Store local material under `.local`, temporary analysis under `work/experiments/<topic>/`, and run output under `work/runs/<date>-<topic>/`. See [workspace storage](workspace-storage.md) for retention and cleanup.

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

[The native checkpoint](../../src/reference/cases/evidence/checkpoint/native-checkpoint.json) records the inputs, counts, source and binary hashes, and signature result for a particular release run. Each linked comparison preserves its own execution date, source, and scope. Live-provider and visible checks retained from earlier builds are historical evidence.

- The XML checks cover reference graphs, unknown metadata, comments, typed attributes, chart profiles, quote details, and legacy hydration. The [compressed database round trip](../../src/reference/cases/xml/compressed-roundtrip/native-compressed-roundtrip.comparison.json) compared seven report sections with the original JAR.
- The [PDF comparison](../../src/reference/cases/evidence/pdf-corpus/native-pdf-corpus.comparison.json) records each accepted, skipped, or protected statement. CSV comparisons exercise the original extractor stage and selected native preview and commit paths. The original CSV file dialog and tokenizer are outside that coverage.
- The provider comparisons distinguish parser fixtures and simulated HTTP transport from authenticated live requests. Local OAuth tests exercise loopback, state, refresh, cancellation, and races. Browser login and the interactive Keychain flow require a separate check.
- GUI evidence should identify the tested build, input, and steps. A screenshot or headless view check covers only the layout or behavior it actually exercises. Record the exact interactions separately from the release check counts.

Historical comparisons can cite `.local/evidence/historical/work/` for logs moved out of the scratch directory. These are the original bytes from the recorded run, not newly generated evidence. Their hashes and execution dates remain unchanged; the files stay local and are not included in source archives.
