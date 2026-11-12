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
5. During iteration, use ownership-selected checks or explicitly choose affected modules/views. Reuse the same worktree and its caches. Build the debug app when needed to inspect a change; avoid clean builds and optimized builds after every edit.
6. At feature completion, run `python3 tools/dev.py verify`. It builds and tests the affected apps. Exercise the changed workflows with separate databases and the public fixture. Use `verify --open` when you will exercise an affected Mac workflow visibly. The iPhone tests launch the app in their own simulator. Shared behavior needs verification on both apps. Record the paths and outcomes checked. Repeat checks only for subsequent changes or unresolved failures. Release candidates retain both build configurations through `release-native.py`.

```sh
python3 tools/dev.py check --affected
python3 tools/dev.py check --modules io,persistence
python3 tools/dev.py check --views
python3 tools/dev.py check --tooling
python3 tools/dev.py verify
```

`check --affected` uses the existing ownership policy for unstaged, staged and untracked edits, runs the selected native modules and complete view suite where required, and always runs Python tooling tests. Use `--affected --base origin/main` to plan committed branch changes instead. A failed planner stops the command; an empty diff retains the policy's full gate. Prose-only exemptions and high-risk changes follow the same rules as CI. This check command does not create an app bundle or disk image.

`check --modules` accepts comma-separated `core`, `io`, `persistence`, `market`, `authentication`, and `private`. Combine it with `--views` or `--tooling` as needed. Plain `check` runs native checks using any existing selectors.

`verify` uses the CI ownership policy for staged, unstaged and untracked files.
Use `verify --base origin/main` for committed branch changes, or pass
repository-relative paths to check one change in a worktree with unrelated
edits. An empty diff checks both apps; explicitly exempt prose checks only
the Python tooling. Use `--platform macos`, `--platform iphone` or
`--platform both` to select an app or a full run deliberately.

| Affected code | Local verification |
| --- | --- |
| Mac only | Native debug checks, local OAuth, all view language modes and the signed debug Mac build |
| iPhone only | UI tests across two disposable iPhone simulators and an unsigned device build |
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

Each development step prints its elapsed time. SwiftPM still evaluates source changes on every build. The packager reuses an app only when input content, bundle content, permissions and code signature match; otherwise it assembles and signs a fresh staging bundle before replacing the old app. Removed resources disappear, and failed signing preserves the previous app. The tracked icon and one-build language runner described above remain in use.

Build caches live under `.local/swift` per checkout. New worktrees start cold; keep related iterations in the same worktree and do not share writable SwiftPM scratch directories between concurrent worktrees. `build-native.py` still defaults to release for packaging; use `dev.py build` or pass `--debug` during development.

The executable Swift suite and headless view checks work with the local Command Line Tools. The XCTest target requires a full Xcode installation in this environment. The [verification guide](VERIFICATION.md) explains the public fixture, the optional suites, and what each layer establishes.

## Build and test the iPhone app

Select full Xcode with iOS support. To run the app interactively, open `src/iOS/CockpitPhone.xcodeproj` and choose the `CockpitPhone` scheme. From the repository root:

```sh
python3 tools/build-phone.py
python3 tools/build-phone.py --sdk iphoneos
python3 tools/test-phone.py --create
```

The tests build once and run on two disposable iPhone simulators. The real app
uses a new database directory per test and the bundled public portfolio.
Use `--workers 1` for a serial run, `--only <method>` for focused tests, or
`--simulator <UDID>` for an existing dedicated test device.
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
them for new version tags on `main` created by the owner or the configured
Factory App. Jobs select the following labels:

| Jobs | Required labels |
| --- | --- |
| Release authorization and publication, native planning, tooling, and the final `native` status, and factory configuration | `self-hosted`, `Linux`, `ARM64`, `cockpit-linux` |
| Native tests and Mac and iPhone builds | `self-hosted`, `macOS`, `ARM64`, `cockpit-macos` |

Keep Docker Desktop and at least one `cockpit-linux` container running, and keep
the Mac signed in with the `cockpit-macos` runner service active. The Linux
container needs Git, Python, Node.js, GitHub CLI, `zip`, and `unzip`. A second
Linux runner can handle independent jobs in parallel. Keep the containers
dedicated to Cockpit with no host data mounts or Docker socket. The Mac needs
full Xcode selected via `xcode-select` with iOS and iOS Simulator SDKs, and the supported Swift toolchain. Install a compatible iOS Simulator runtime for the iPhone CI interaction tests. Native
pull request jobs from forks or other contributors use GitHub-hosted runners.
The repository owner can select `runner: self-hosted` for a manual verification
run or enter an existing version tag on `main` to run the full release pipeline
locally.

## Factory checks and ownership

`factory/ownership.json` maps every tracked path to a module, its guide, checks and risk level. The first matching rule wins. High-risk changes select the complete integrated gate. Pull requests targeting `main` combine their selected native modules into one macOS job, sharing compiled dependencies with view checks and the debug app. Pushes to the branch do not start the native gate. Release tags run the full gate with optimized native assertions and package a disk image without restoring Swift build caches.

The `app.presentation` entry is an explicit allowlist of audited styling, chart-height, heading, translation and declarative scene-map files. Changes confined to these files run the **complete** headless view suite (including localization, privacy and app-state checks) and build/sign the debug app; they omit separate native business-rule execution. A changed State file, unaudited view, shared financial component or contract promotes the combined plan to its owning checks. Never add a screen to this allowlist merely because it lives in `Views/`; first check its data mutations, report calculations and imports. New behavior must retain owning native regressions. UI scene updates, both launch languages and an isolated visible smoke test remain required for UI changes.

The `docs.prose` entry allows only the listed README, Quickstart and PNG images to omit both app builds. Python/Node tooling tests and ownership validation still run on Linux. Contributor instructions, reference cases and unknown paths do not get this exemption. An empty diff selects full verification; an invalid/missing base or unowned path fails planning. Renames are considered as deletion plus addition, so neither side can hide required checks. Legacy root paths (`Shared/**`, `macOS/**`, `iOS/**`, `Checks/**`, `Tests/**`, `CLI/**`, `Support/**` and `native/**`) retain high-risk ownership so deletion sides of layout migrations still select both app gates. Current code lives under `src/` and `tests/`.

Core changes select the full native gate because every adapter depends on its model and numeric contracts. Market-data changes select authentication checks as well as provider checks. Both also run the app integration suite; runtime selection must cover consumers, not just the directory that changed.

Platform routing and test scope are separate. The `ci.platform_paths` section of `factory/ownership.json` lists paths exclusive to macOS or iPhone. For example, Mac views and `DesignSystem` are macOS-only; `CockpitPhoneUI` and the Xcode target are iPhone-only. `AppCharts`, shared feature state, persistence and the package manifest exercise both apps. Unclassified paths keep both gates. Register new platform-specific tooling here and verify its plan before relying on a skip.

The required `native` status always checks the plan and Linux tooling. It requires success for each selected app and an intentional skip for the other. The iPhone scope includes the unsigned device build and the simulator UI suite, which builds the test products once and splits all discovered scenarios across two disposable simulators. Each worker owns its own simulator, test log and XCTest result bundle. On failure CI retains the results and logs for seven days. Manual runs support `platform: both`, `macos` or `iphone`. A package run requires macOS; authorized version tags always verify both apps and package the Mac release. `ci.package_paths` lists inputs that require a DMG in addition to the checks when macOS is affected.

CI does not capture or publish screenshots. Capture visual evidence locally when a change needs it. The legacy `screenshots` status runs on Linux without building an app to support existing branch rules.

The macOS jobs cache `.local/swift/{build,clang,modules,cache}`. The iPhone jobs cache Xcode intermediates, module and SDK stat caches separately for `iphonesimulator` and `iphoneos`. Keys include runner architecture, active SDK and compiler, OS build, workspace and build inputs, with a fallback across revisions that share those inputs. Each job still invokes its build tool to validate inputs. The caches exclude app bundles, simulator data, portfolios, credentials and results. Release tags skip cache restoration. Use step durations and cache-hit output from successive CI runs to measure savings.

```sh
python3 tools/affected-checks.py --validate
python3 tools/affected-checks.py --base origin/main --ci
python3 tools/affected-checks.py --full --platform iphone --ci
python3 tools/affected-checks.py --full --matrix
python3 tools/affected-checks.py --package --matrix
PP_CHECK_SUITES=io.pdf.comdirect python3 tools/check-native.py
PP_VIEW_SUITES=imports.pdfimportreview python3 tests/macOS/ViewChecks/check.py
python3 -m unittest discover -s tools -p 'test_factory.py'
```

Native suites implement `CheckSuite` in their owning check file. Add a unique dotted name and run `python3 tools/generate-check-registry.py`. View scenarios implement `ViewCheckSuite`; regenerate them with `python3 tools/generate-view-registry.py`. The runners reject stale registries and unknown or empty suite selections. Module registry filenames are unique because the Apple Swift build system emits localization sidecars by basename.

Reference work packages live under `src/reference/cases/`. Run `python3 tools/generate-reference-catalog.py --check` to validate manifest ownership, checksums and registered suites. `tools/new.py case <domain>/<id> --module <module> --suite <suite>` creates a pending case from the template. Existing PP source labels resolve through generated aliases; new checks should use logical case IDs and artifact keys.

PDF adapters live in `src/Shared/Importers/PDF`. Start one with `python3 tools/new.py pdf-adapter NewBank --module io.pdf --suite io.pdf.newbank`; it creates the adapter, its check and its pending reference case in their owning folders. Choose an unused dispatch priority before the fallback. Regenerate `tools/generate-pdf-registry.py`, the check registry and the reference catalog before running the focused suite. `PP_CHECK_SUITES=io.pdf.dispatch python3 tools/check-native.py` checks frozen routing, allowed overlaps and input hashes.

## Create a feature work package

```sh
python3 tools/new.py feature ExampleFeature
python3 tools/generate-view-registry.py
python3 tools/check-app-boundaries.py
PP_VIEW_SUITES=view.examplefeature python3 tests/macOS/ViewChecks/check.py
```

The template creates State, Views, a local guide and a smoke suite under `tests/macOS/ViewChecks/ExampleFeature`. SwiftPM discovers the feature target and test dependency without editing Package.swift or AppModel. Compose the Mac screen in AppShell and add its iPhone workflow in CockpitPhoneUI. Pass DocumentReading/DocumentEditing into new state and use a test double for focused checks. Never import another Feature target. Put shared workflow state under FeatureState, value formatting and editor rules in AppPresentation, and shared Swift Charts views in AppCharts. Keep Mac layout components in DesignSystem and financial rules in Core. Localization resources live under src/Shared/App/AppContracts/Resources.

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

## Software factory and screenshot scenes

See [Software factory](SOFTWARE_FACTORY.md) for activation, workflow compilation and rollout. For changed Mac views, update `src/macOS/CockpitApp/ScreenshotScenes.swift` and `.github/factory/scene-map.yml`. For changed iPhone views, update `src/iOS/CockpitPhoneUI/Preview/PhonePreviewScenes.swift` and `.github/factory/phone-scene-map.json`. Use `tools/capture-phone.py --create --scene overview` after an iPhone simulator build for a local capture without building the Mac preview. Capture shared chart changes on both platforms. Capture public-fixture scenes with `python3 tools/capture-screenshots.py --changed-files <paths...>` after an app build. For an explicit local scene selection, pass a file containing `<!-- factory:screenshots dashboard payments@de -->` with `--body-file`; launch renders in both languages. Use an isolated database for smoke tests and the public fixture for screenshot artifacts.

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
