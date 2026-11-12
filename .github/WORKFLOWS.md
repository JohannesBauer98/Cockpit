# Continuous integration and releases

## Pull requests

Opening or reopening a PR, or pushing commits to its branch, starts the
[native workflow](workflows/native.yml) if the PR targets `main`.

```mermaid
flowchart TD
    PR["Open, update or reopen a PR"]
    PR -->|Targets main| Plan["Linux planning<br/>and tooling tests"]
    PR -->|Targets main| Legacy["screenshots<br/>Compatibility status"]
    Plan -->|Mac selected| Mac["macOS Checks<br/>Debug app or DMG"]
    Plan -->|iPhone selected| Sim["iPhone Builds<br/>Selected UI tests on one simulator"]
    Plan -->|iPhone selected| Device["iPhone Builds<br/>Unsigned device"]
    Plan -->|No app selected| Gate["Required status: native"]
    Mac --> Gate
    Sim --> Gate
    Device --> Gate
```

Planning and tooling can run in parallel. Mac-only and iPhone-only changes
select their respective jobs; shared changes select both. Only the explicit
prose and image allowlist can skip both app builds. Package inputs select the
DMG job. The `native` status requires a successful plan, tooling and every
selected job. The simulator job builds once and runs the workflows selected
by the changed paths on one disposable simulator. The job summary shows the
selected test methods and any paths using fallback smoke coverage. On failure
CI retains the simulator results and logs.

Normal Mac verification builds its selected products together before executing
checks. App-only changes omit the independent domain-check executable; shared,
unclassified and explicit full scopes retain it. All selected Mac scopes run
all view language modes. Release jobs retain the full optimized domain checks
and all view checks. iPhone caches retain build products and intermediates;
Xcode still validates inputs and regenerates the simulator test specification.
Both iPhone build paths emit build timing summaries for comparisons.

CI does not capture or publish screenshots. The [legacy status workflow](workflows/pr-screenshots.yml)
also responds to PR edits and retains the `screenshots` check without a build
so existing branch rules do not block merges.
After the owner retires that status requirement, the compatibility workflow can be deleted.
Use the [local visual verification guide](../docs/contributing/screenshots.md#local-screenshot-scenes)
for UI evidence.

## Start a release

Merging or pushing directly to `main` does not start a native build. A new
version tag pushed by the repository owner does.

```mermaid
flowchart TD
    Tag["New vMAJOR.MINOR.PATCH tag<br/>by the owner"]
    Manual["Owner runs on main<br/>with an existing release_tag"]
    Tag --> Auth["Authorize the tag and resolve its commit on main"]
    Manual --> Auth
    Auth --> Plan["Linux planning and tooling<br/>Full verification selected"]
    Plan --> Mac["macOS Checks<br/>Optimized checks, DMG and source ZIP"]
    Plan --> Sim["iPhone Builds<br/>Full UI suite on two simulators"]
    Plan --> Phone["iPhone Builds<br/>Unsigned Release build"]
    Mac --> Gate["Required status: native"]
    Sim --> Gate
    Phone --> Gate
    Gate -->|Success| Publish["GitHub Release<br/>Publish the Mac DMG and source ZIP"]
```

The iPhone jobs are verification only. They do not sign or distribute an
iPhone build, or upload anything to TestFlight or the App Store.

As repository owner, push a new `vMAJOR.MINOR.PATCH` tag on a commit from `main` that includes the release workflow. For example, from a checkout with the latest `origin/main`:

```sh
git fetch origin main
git tag -a v0.4.5 origin/main -m "Cockpit 0.4.5"
git push origin refs/tags/v0.4.5
```

Use an unused version for each release. The tag supplies the app version and triggers the full checks on the local Linux and Apple Silicon runners. After the checks pass, a local Linux runner publishes `Cockpit-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and `Cockpit-Quellcode.zip` to GitHub Releases.

To build and publish an existing tag using the current workflow, open **Actions → Native macOS and iPhone quality gate → Run workflow** as the repository owner, select `main`, and enter the tag in `release_tag`. The workflow resolves the tag to its original commit, checks it against `main`, and runs all release checks on the local runners.

To test packaging without publishing, choose a branch in **Run workflow**, select `mode: package`, `platform: macos` and `runner: self-hosted`, and leave `release_tag` empty. See [CI runners](#ci-runners) for host requirements.

## Package a local release candidate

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

## CI logs and caches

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
