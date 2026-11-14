# Continuous integration and releases

The [macOS release workflow](workflows/macOS.yml) builds a release when the
repository owner pushes a new `vMAJOR.MINOR.PATCH` tag for a commit on `main`.
Pull requests and branch pushes do not start Actions jobs. Local tests,
builds, verification, and [visual evidence](../docs/contributing/screenshots.md#local-screenshot-scenes)
are manual operations. Run `python3 tools/dev.py verify` when you choose to
verify, or explicitly request the desired scope from the agent. Implementation
and PR creation do not require these operations; record what was not run.

The release gate requires the macOS checks; iPhone checks run in a separate
[manual workflow](#run-the-iphone-checks-on-demand). Branch protection must match
the configured workflows; no pull-request job is required by this repository.

## Start a release

For source-only review, the [manual inspection workflow](workflows/source-inspection.yml)
runs `python3 tools/dev.py inspect` on Linux. It checks maintained links and paths,
localization syntax and format arguments, source boundaries, the compatibility
surface and generated registries. It does not evaluate the Swift manifest, run
tests or compile apps. It starts only through an explicit workflow dispatch.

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
    Auth --> Plan["Linux planning and tooling<br/>Full verification"]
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
Actions. If the hosted runners are unavailable, use the manual workflow below
to build the existing tag on a Mac.

## Build an existing tag on a local Mac runner

Register an Apple Silicon Mac as a [repository runner](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners)
with the custom label `cockpit-macos-release` and the default labels
`self-hosted`, `macOS`, and `ARM64`. Use the macOS developer tools described in
the [development guide](../docs/contributing/development.md). Keep the runner
online for the duration of the build.

On GitHub, open **Actions → Manual macOS build on local runner → Run workflow**,
keep the branch set to `main`, and enter an existing version tag such as
`v0.5.3`. Only the repository owner can start the build. It runs on the local
Mac and uploads the DMG and source ZIP as a single Actions artifact. It does
not create a tag or publish a GitHub Release.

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

GitHub creates a fresh hosted virtual machine for each job except the manual
macOS build for an existing tag.

| Jobs | Runner |
| --- | --- |
| Tag authorization, planning, tooling, release gate and publication | `ubuntu-24.04` |
| macOS checks and packaging, manual iPhone simulator and device checks | `macos-26` (Apple Silicon) |
| Manual macOS build for an existing tag | `self-hosted`, `macOS`, `ARM64`, `cockpit-macos-release` |

Release jobs build on fresh runners without restoring build caches.
The manual iPhone simulator job builds once, runs the full suite across two
disposable simulators, and retains logs and XCTest results for seven days
on failure.
