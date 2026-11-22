# Continuous integration and releases

The [macOS release workflow](workflows/macOS.yml) builds a release when the
repository owner pushes a new `vMAJOR.MINOR.PATCH` tag for a commit on `main`.
Pull requests and branch pushes do not start Actions jobs. Local tests,
builds, verification, and [visual evidence](../docs/contributing/screenshots.md#local-screenshot-scenes)
are manual operations. Run `python3 tools/dev.py verify` when you choose to
verify, or explicitly request the desired scope from the agent. Implementation
and PR creation do not require these operations; record what was not run.

If a branch protection rule or ruleset for `main` requires the old `native`
or `screenshots` pull request checks, remove those requirements before
merging this change. The release gate requires only the macOS checks; iPhone
checks run in a separate [manual workflow](#run-the-iphone-checks-on-demand).

## Start a release

As repository owner, push an unused version tag on a commit from `main`
that includes the release workflow. For example, from the repository root:

```sh
git fetch origin main
git tag -a v0.5.0 origin/main -m "Cockpit 0.5.0"
git push origin refs/tags/v0.5.0
```

```mermaid
flowchart TD
    Tag["New vMAJOR.MINOR.PATCH tag<br/>pushed by the owner"]
    Tag --> Auth["Authorize the tag and resolve its commit on main"]
    Auth --> Plan["Planning and tooling<br/>Full verification"]
    Plan --> Mac["macOS checks<br/>Optimized checks, DMG and source ZIP"]
    Mac --> Gate["Release gate: native"]
    Gate -->|Success| Publish["GitHub Release<br/>Publish the Mac DMG and source ZIP"]
```

The tag sets the Mac app version. After all checks pass, CI publishes
`Cockpit-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and `Cockpit-Quellcode.zip` to
GitHub Releases. The release runs no iPhone checks; a failing iPhone test
cannot block a Mac release. For iPhone coverage, run
`python3 tools/dev.py verify --platform iphone` locally or start the manual
workflow below.

## Run the iPhone checks on demand

The [manual iPhone workflow](workflows/iOS-iPhone.yml) runs only when the
repository owner starts it. It is not part of the release gate, signs nothing
and produces no installable artifact. Choose:

- `ref`: the branch, tag or commit to check. A `vMAJOR.MINOR.PATCH` tag also
  sets the device app version.
- `checks`: `both` (default), `simulator` for the full UI suite on two
  disposable simulators, or `device` for the unsigned device build.
- `configuration`: `Release` (default) or `Debug` for the device build.

```sh
gh workflow run iOS-iPhone.yml -f ref=v0.5.0
gh workflow run iOS-iPhone.yml -f ref=main -f checks=simulator
```

To retry a failed release, re-run the original tag workflow in GitHub
Actions. A re-run uses the workflow from the tagged commit. If that workflow
predates the runner switch, use the manual workflow on `main` to build the
existing tag with the current runner selection.

## Build an existing tag

On GitHub, open **Actions → Manual macOS build for an existing tag → Run workflow**,
keep the branch set to `main`, and enter an existing version tag such as
`v0.5.4`. Only the repository owner can start the build. It uses the selected
runner and uploads the DMG and source ZIP as a single Actions artifact.
To publish the result, download and extract the artifact, then create a release
for the existing tag and attach both files in GitHub Releases.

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

Disk images use `Cockpit-<MAJOR.MINOR.PATCH>-macOS-<architecture>.dmg`, for example `dist/Cockpit-0.4.4-macOS-arm64.dmg`. The script derives the version from the built app and the architecture from its executable: `arm64` for Apple Silicon, `x86_64` for Intel, or `universal` for both. The app currently builds for the host architecture. Omit `--version` to use the default in `build-mac.py`. An optional destination path must use the same canonical filename; existing files are never replaced.

The local signature is ad hoc. Both the disk image and the directory created by `package-native.py` include `macOS First Launch.txt`, copied from `docs/macos-first-launch.txt`, explaining the missing Apple notarization and the **Open Anyway** steps. Keep this text synchronized with the README installation instructions.

## CI runners

Set the repository variable `COCKPIT_RUNNER` under **Settings → Secrets and
variables → Actions → Variables** before starting a run.

| Value | Runner |
| --- | --- |
| `github-hosted` (default) | `macos-26` for macOS and iPhone builds and checks. `ubuntu-24.04` for tag authorization, planning, tooling, the release gate and publication. |
| `self-hosted` | The registered Apple Silicon Mac for every job. |

For `self-hosted`, [register an Apple Silicon Mac as a repository runner](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners)
with the custom label `cockpit-macos-release` and the default labels
`self-hosted`, `macOS`, and `ARM64`. Use the macOS developer tools described in
the [development guide](../docs/contributing/development.md). Make `python3`,
`gh`, and `jq` available on the runner's `PATH`. The iPhone jobs also require
full Xcode with the iOS SDK and an installed iOS Simulator runtime for the
simulator suite. Keep the runner online for the duration of the run.

Workflows check out the sources without restoring build caches.
The manual iPhone simulator job builds once, runs the full suite across two
disposable simulators, and retains logs and XCTest results for seven days
on failure.
