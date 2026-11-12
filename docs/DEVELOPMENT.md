# Development

Run these commands from the repository root. Use macOS with Swift 6.1 or newer, Apple Command Line Tools or Xcode, and Python 3. The scripts use the macOS SDK of the active developer tools, as reported by `xcrun --sdk macosx`. Set `DEVELOPER_DIR` for a single command to use a different installed Xcode or the Command Line Tools. The app targets macOS 14 and later. Java and ECJ are needed for independent Portfolio Performance comparisons.

Use the [source layout](SOURCE_LAYOUT.md) to find the target that owns your change.

## Build and open an isolated session

```sh
python3 tools/dev.py open
```

`dev.py open` builds a debug app at `.local/dev/Cockpit.app` and opens a new instance with a fresh `.local/smoke.*` data directory, printed on launch. Use `--data-directory "$PWD/.local/<directory>"` to reuse a development session. `dev.py build` only builds. Development output stays separate from release bundles in `dist/`.

Import `src/reference/synthetic.xml` or another fixture under `src/reference/`. From **New Portfolio File …**, create a SQLite database in the isolated directory, then choose **File → Import PP XML …** and select that fixture. Keep exported XML and database backups in separate files. The app's live portfolio directory is `~/Library/Application Support/Cockpit/Portfolios/`.

For a standalone Mac smoke test, use `python3 tools/dev.py smoke`. It builds
and opens an isolated session. When you finish checking the app, press Enter
in the terminal to quit that instance. You can also close the window or
interrupt the runner with Ctrl-C. Resolve any pending confirmation in Cockpit
if it asks before quitting.

## Application icon and repeated checks

App builds copy the pre-rendered `src/macOS/Resources/Cockpit.icns` without invoking
Swift for the icon. After changing `tools/icon.swift` or `tools/native_icon.py`, run
`python3 tools/native_icon.py` and commit both generated files under
`src/macOS/Resources/`. The build validates their fingerprints and stops with a
regeneration command if the asset is missing or stale.

`python3 tests/macOS/ViewChecks/check.py` builds `PortfolioViewChecks` once, then launches
that executable separately for the fresh-language, German, and English checks.
Each launch retains its startup language settings and the shared toolchain environment.

## Implement a change

```mermaid
flowchart TD
    Change{"What are you doing?"}
    Change -->|Iterating on code| Check["dev.py check --affected"]
    Change -->|Finishing a change| Verify["dev.py verify<br/>Test and build affected apps"]
    Verify -->|Exercise a Mac workflow| Smoke["Add --open<br/>Press Enter to quit the test app"]
    Change -->|Preparing a release candidate| Release["release-native.py<br/>Run both Swift configurations<br/>and record a checkpoint"]
```

1. Check `git status --short` and read the closest `AGENTS.md`. The Swift package manifest defines target dependencies. The [architecture guide](ARCHITECTURE.md) explains the data boundaries.
2. For changed financial or format behavior, inspect the pinned PP release source and establish the expected result with the installed JAR.
3. Extend the owning target. Add or update a focused regression when the available checks would miss the changed behavior. Update scope and evidence paths if the verification changes.
4. Design the behavior for Mac and iPhone. Put common state, commands and presentation data in shared Swift targets. Keep desktop and touch navigation and platform services in the respective shells. A feature PR should include both workflows or document an OS-specific limitation and its reason.
5. During iteration, select checks by affected platform or explicitly choose modules and views. Reuse the same worktree and its caches. Build the debug app when needed to inspect a change; avoid clean builds and optimized builds after every edit.
6. At feature completion, run `python3 tools/dev.py verify`. It builds and tests the affected apps. Exercise the changed workflows with separate databases and the public fixture. Use `verify --open` when you will exercise an affected Mac workflow visibly. The iPhone tests launch the app in their own simulator. Shared behavior needs verification on both apps. Record the paths and outcomes checked. Repeat checks only for subsequent changes or unresolved failures. Release candidates retain both build configurations through `release-native.py`.

```sh
python3 tools/dev.py check --affected
python3 tools/dev.py check --modules io,persistence
python3 tools/dev.py check --views
python3 tools/dev.py check --tooling
python3 tools/dev.py verify
```

`check --affected` selects platforms from unstaged, staged and untracked edits. It runs all Mac view suites when Mac is affected. Native domain suites also run unless every relevant change is confined to known app code or Mac view checks. An empty diff runs both suites. Python tooling tests always run. Use `--affected --base origin/main` to plan committed branch changes instead. A failed planner stops the command. This check command does not create an app bundle or disk image.

`check --modules` accepts comma-separated `core`, `io`, `persistence`, `market`, `authentication`, and `private`. Combine it with `--views` or `--tooling` as needed. Plain `check` runs native checks using any existing selectors.

`verify` uses the CI platform and iPhone test plan for staged, unstaged and untracked files.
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

Each development step prints its elapsed time. SwiftPM still evaluates source changes on every build. Mac verification builds the selected products in one SwiftPM invocation: `MacAppBuild` links the app and view checks; `MacVerificationBuild` also links the domain checks. Neither aggregation target is part of a shipping app. The checks execute those freshly built binaries, then the packager assembles the debug app without a second compilation. A failed build or check stops the command. Standalone check commands still validate and build their own products.

The packager reuses an app only when input content, bundle content, permissions and code signature match; otherwise it assembles and signs a fresh staging bundle before replacing the old app. Removed resources disappear, and failed signing preserves the previous app. The tracked icon and one-build language runner described above remain in use.

Build caches live under `.local/swift` per checkout. New worktrees start cold; keep related iterations in the same worktree and do not share writable SwiftPM scratch directories between concurrent worktrees. `build-native.py` still defaults to release for packaging; use `dev.py build` or pass `--debug` during development.

The executable Swift suite and headless view checks work with the local Command Line Tools. The XCTest target requires a full Xcode installation in this environment. The [verification guide](VERIFICATION.md) explains the public fixture, the optional suites, and what each layer establishes.

## Build and test the iPhone app

Select full Xcode with iOS support. To run the app interactively, open `src/iOS/CockpitPhone.xcodeproj` and choose the `CockpitPhone` scheme. From the repository root:

```sh
python3 tools/build-phone.py
python3 tools/build-phone.py --sdk iphoneos
python3 tools/test-phone.py --create
```

The test runner builds once. A full run uses two disposable simulators; a
focused run uses one. The real app uses a new database directory per test and
the bundled public portfolio. Use `--only <method>` (repeat as needed) to pick
tests manually, or `--simulator <UDID>` for an existing dedicated test device.
CI uses the same runner. The [iPhone workflow inventory](IPHONE_PARITY.md)
tracks what still needs visible coverage. See the [iPhone guide](../src/iOS/README.md)
for development signing. `python3 tools/capture-phone.py` can render the debug
scene catalog at iPhone width on Mac; pass `--simulator <UDID> --app <path>`
to capture from the dedicated simulator. Both modes use synthetic data.

## Interface conventions

Follow the [UI guidelines](UI_GUIDELINES.md) for shared components, interaction patterns, localization, financial privacy, and the UI change checklist.

## Build and package a release candidate

```sh
python3 tools/release-native.py
```

Keep the source tree and verification inputs stable while the command runs. The release script executes the native checks in debug and optimized configurations, the local OAuth protocol checks, headless view checks, release tooling tests, and an ad hoc signed app build. Logs stay in `.local/releases/`. The checkpoint records the verified inputs and binary hash. Add `--with-optional-checks` to include explicitly set `PP_*` verification options.

Commit the checked tree before packaging the app and tracked sources.

```sh
python3 tools/package-native.py dist/Cockpit-0.3.0
```

Packaging requires a clean checkout and verifies the checkpoint and code signature. Build a local Apple Silicon disk image with the following command.

```sh
python3 tools/build-dmg.py --version 0.4.4
```

Disk images use `Cockpit-<MAJOR.MINOR.PATCH>-macOS-<architecture>.dmg`, for example `dist/Cockpit-0.4.4-macOS-arm64.dmg`. The script derives the version from the built app and the architecture from its executable: `arm64` for Apple Silicon, `x86_64` for Intel, or `universal` for both. The app currently builds for the host architecture. Omit `--version` to use the default in `build-native.py`. An optional destination path must use the same canonical filename; existing files are never replaced.

The local signature is ad hoc. Both the disk image and the directory created by `package-native.py` include `macOS First Launch.txt`, copied from `docs/macos-first-launch.txt`, explaining the missing Apple notarization and the **Open Anyway** steps. Keep this text synchronized with the README installation instructions.

GitHub Actions uses the same naming rule. Follow the [release procedure](../.github/WORKFLOWS.md#start-a-release) to build on the local runners and publish the disk image and matching source archive to GitHub Releases. Repository access is required for downloads from a private release.

## CI runners

Owner-authored pull requests from this repository targeting `main` use local
runners when the repository owner triggers the run. The native gate also uses
them for new version tags on `main` created by the owner. Jobs select the following labels:

| Jobs | Required labels |
| --- | --- |
| Release authorization and publication, native planning, tooling, and the final `native` status | `self-hosted`, `Linux`, `ARM64`, `cockpit-linux` |
| Native tests and Mac and iPhone builds | `self-hosted`, `macOS`, `ARM64`, `cockpit-macos` |

Keep Docker Desktop and at least one `cockpit-linux` container running, and keep
the Mac signed in with the `cockpit-macos` runner service active. The Linux
container needs Git, Python, GitHub CLI, `zip`, and `unzip`. A second
Linux runner can handle independent jobs in parallel. Keep the containers
dedicated to Cockpit with no host data mounts or Docker socket. The Mac needs
full Xcode selected via `xcode-select` with iOS and iOS Simulator SDKs, and the supported Swift toolchain. Install a compatible iOS Simulator runtime for the iPhone CI interaction tests. Native
pull request jobs from forks or other contributors use GitHub-hosted runners.
The repository owner can select `runner: self-hosted` for a manual verification
run or enter an existing version tag on `main` to run the full release pipeline
locally.

## Native CI and platform selection

`tools/affected-checks.py` selects the apps for native CI and `dev.py`. Changes
under `src/macOS/` or `src/iOS/`, their tests and their dedicated tools select
the respective platform. Shared and unclassified files select both. Mac checks
include every view suite. Known app-only changes (`src/macOS/`,
`src/Shared/App/`, and `tests/macOS/`) omit the independent `PortfolioChecks`
executable, which has no dependency on those app targets. Domain code, fixtures,
shared test support, build configuration, and unknown paths retain all native
suites. Mixed changes take the union. Explicit full runs and releases retain
both suites. Only the README, Quickstart and PNGs
under `docs/images/` can skip both builds; Python tooling tests still run. An
empty diff selects both apps. An invalid base fails planning. Both paths of a
rename count so that moving a file between platforms checks both.

The iPhone test plan combines the workflows selected by each changed path.
Keep the path rules and XCTest method names in `tools/affected-checks.py`
current when adding tests or moving a feature. A detected change to a test
method runs that method; changes to suite helpers and unmapped iPhone or
shared paths use smoke coverage. Check `iphone_unmapped` in the plan when a
path should have its own workflow. Tooling checks catch stale method names,
and the runner validates selected methods against Xcode's discovery.

The required `native` status checks the plan, Linux tooling and every selected
app job. The iPhone scope includes the unsigned device build and the planned
UI tests on one disposable simulator. Release tags and explicit full runs
run all discovered tests across two simulators. The runner reports test counts,
build time and time spent booting and testing. On failure CI retains the logs
and XCTest results for seven days. Manual runs support `platform: both`,
`macos` or `iphone`. A package run requires macOS; authorized version tags
always verify both apps and package the Mac release. Packaging inputs such as
the Swift manifest or Mac bundle resources require a DMG in addition to the
Mac checks.

CI does not capture or publish screenshots. Capture visual evidence locally when a change needs it. The legacy `screenshots` status runs on Linux without building an app to support existing branch rules.

The macOS jobs cache `.local/swift/{build,clang,modules,cache}`. The iPhone jobs
cache Xcode intermediates **and build products**, plus module, explicit SDK
module and SDK stat caches, separately for `iphonesimulator` and `iphoneos`. Keeping products with
their intermediates avoids rebuilding missing outputs after cache restoration.
Simulator products use an ad hoc signature; device products are unsigned.
Keys include runner architecture, active SDK and compiler, OS build, workspace
and build inputs, with a fallback across compatible revisions. Each job still
invokes its build tool to validate current inputs; a cache hit never skips a
build or test. The simulator runner regenerates its test-run specification.
Simulator data, portfolios, credentials and test results are not cached.
Release tags skip cache restoration.

Mac verification prints its combined build duration. Both iPhone build paths
print Xcode's build timing summary (the simulator also retains it in `build.log`).
Compare cold, unchanged, app-only and shared-code builds, including cache
restore/save time and which compile/link tasks actually run. Do not infer a
speedup from a cache hit alone or add the savings from overlapping changes.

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

```sh
python3 tools/affected-checks.py --base origin/main
python3 tools/affected-checks.py --full --platform iphone
python3 tools/affected-checks.py --full --package
PP_CHECK_SUITES=io.pdf.comdirect python3 tools/check-native.py
PP_VIEW_SUITES=imports.pdfimportreview python3 tests/macOS/ViewChecks/check.py
```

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
suite checks routing, allowed overlaps and input hashes.

## Add a feature

Create a PascalCase feature directory under `src/macOS/CockpitApp/Features/`
with State, Views and a local guide. Add a smoke suite under
`tests/macOS/ViewChecks/`. SwiftPM discovers the feature target and test
dependency. Compose the Mac screen in AppShell and add the equivalent iPhone
workflow in CockpitPhoneUI. Pass DocumentReading/DocumentEditing to new state
and use a test double for focused checks. Put shared workflow state in
FeatureState, value formatting and editor rules in AppPresentation, and shared
charts in AppCharts. Keep Mac layout in DesignSystem and financial rules in Core.

Existing screens use AppInterface's compatibility FeatureModel; its callback bindings live in AppShell/AppComposition.swift. Do not put feature behavior into AppModel or grow the compatibility bridge for new features. Source builds and view checks validate application boundaries before compiling.

## Upgrade from Vermögen

Cockpit uses the bundle identifier `de.johannes.cockpit` and copies preferences
from `de.johannes.vermoegen` once, preserving any existing Cockpit preferences.
Existing installations continue using `~/Library/Application Support/Vermoegen/`
so database paths, recent portfolios and retrieval metadata remain intact. New
installations use `~/Library/Application Support/Cockpit/`. Keychain entries are
read from the previous services when no Cockpit entry exists; saving credentials
replaces the previous entry, and signing out removes both services.

Existing check commands can continue selecting another PP XML file with
`VERMOEGEN_EXAMPLE_XML`. A nonempty `COCKPIT_EXAMPLE_XML` takes precedence.
Historical reference evidence and upstream financial labels retain their recorded names.

## Local screenshot scenes

Update the relevant scene in `ScreenshotScenes.swift` on Mac or
`PhonePreviewScenes.swift` on iPhone when changing a view. Build the affected
app and select the scenes explicitly. Both commands capture German and English
by default with synthetic data. Capture shared UI changes on both platforms.

```sh
python3 tools/dev.py build
python3 tools/capture-screenshots.py --list-scenes
python3 tools/capture-screenshots.py --scene dashboard --scene payments-matrix
python3 tools/build-phone.py
python3 tools/capture-phone.py --create --scene overview
```

Use an isolated database to exercise workflows and record interactive checks
separately from screenshot results.

## README screenshots

Use only synthetic data for public images. `tools/prepare-screenshots.py` derives a
fixed demonstration from the public `src/reference/synthetic.xml` skeleton, with
invented fund names, prices, cash flows, allocation targets and dashboard widgets.
It never reads local portfolios and refuses to overwrite its XML output.

```sh
python3 tools/prepare-screenshots.py
python3 tools/build-native.py
open -n --env COCKPIT_DATA_DIR="$PWD/.local/screenshots" "$PWD/dist/Cockpit.app" \
  --args -interfaceLanguage en -AppleInterfaceStyle Light
```

Create a fresh `.local/screenshots/Demo.sqlite` in the file picker, then import
`.local/screenshots/Cockpit-Demo.xml`. Keep this database separate from the databases used by the checks. Use English, Light appearance, a 1360 × 900-point window, and a valuation date
of 6 November 2026. Overview uses **Return → 1Y**, the security chart uses **1Y**,
and Payments uses **All Time → Matrix**. Dashboard widgets retain their default
periods. For Allocation, choose **Classifications** and calculate rebalancing. The six README views are Overview, Dashboards, Allocation, Payments,
statement import preview, and a security's price chart. The PDF preview uses a
temporary text-based PDF rendered from the public synthetic fixture
`src/reference/cases/pdf/genobroker/synthetic-kauf-abgestimmt.txt`; no original bank
PDF or private data is used. This verifies that generated document's preview,
not the extraction layout of real bank PDFs.

Capture only the app window, without the desktop or other apps. The committed
content images omit the 52-point title bar and 23-point status bar and use
1360 × 825 pixels. The PDF dialog is centered on a neutral canvas of that size. On macOS,
`screencapture -o -l <window-id> <output.png>` can capture a chosen window without
its shadow; window IDs vary by session. Save PNGs under `docs/images/`, resize to
a common width, and optimize losslessly or with a visually checked palette,
aiming below 500 KB per image. Extract `app-icon.png` from the 256-pixel PNG
representation in `src/macOS/Resources/Cockpit.icns`; do not redraw the icon.
Inspect every final image and the README rendering before committing.

## Workspace storage

`work/` and `.local/` are ignored and excluded from release archives. Use these locations from the repository root:

| Location | Purpose and lifetime |
| --- | --- |
| `work/pp-<version>/` | Retained upstream source for the pinned comparison baseline; do not remove during scratch cleanup. |
| `work/experiments/<topic>/` | Temporary probes and drafts for an active task. Remove when the task is complete after reviewing unique work. |
| `work/runs/<date>-<topic>/` | Temporary logs and renderings from one run. Keep the outputs actually cited as evidence before removing a run. |
| `.local/oracle/` | Local oracle toolchain, compiled harnesses, and generated comparison inputs, including `pp-calendar-reference.txt` used by `tools/oracle/CalendarCheck.swift`. |
| `.local/evidence/historical/work/` | Original local logs cited by historical comparisons; preserve their bytes and recorded hashes. |
| `.local/drafts/` | Unmerged implementation drafts retained for review before removal. |
| `.local/plans/` | Local proposals retained for review; maintained contributor documentation belongs in `docs/`. |
| `.local/cleanup/<date>/` | Verified compressed backup and file manifest from a cleanup. By default, retain for at least 30 days and review unique drafts before removing; the owner may explicitly request earlier removal. |

Use descriptive topic names and dated run directories instead of accumulating `final`, `repeat`, and numbered copies in the root of `work/`. Refer to maintained sources and fixtures rather than copying entire source trees into experiments. Put reusable runners in `tools/` and reviewed public fixtures and comparisons in `src/reference/`, retaining provenance and license notices. Keep private inputs and results in `.local/`.

Before moving cited evidence, verify its hash, update the storage path in the comparison, and preserve the original execution date and all input, source, and binary hashes. A storage migration is not a new verification run. Historical local evidence is not expected to be present in a fresh checkout.

A cleanup manifest records each original file's path, size, SHA-256, action, and retained location or archive member. To restore an archived experiment, extract only the selected members into a separate directory, verify their hashes against the manifest, and review them before returning them to `work/experiments/`. Archived one-off patch scripts are historical material and must not be rerun without review. Do not expire cleanup backups automatically.
