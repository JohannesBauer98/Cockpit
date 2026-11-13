# Continuous integration and releases

The [native workflow](workflows/native.yml) builds a release when the
repository owner pushes a new `vMAJOR.MINOR.PATCH` tag for a commit on `main`.
Pull requests and branch pushes do not start Actions jobs. Local tests,
builds, verification, and [visual evidence](../docs/contributing/screenshots.md#local-screenshot-scenes)
are manual operations. Run `python3 tools/dev.py verify` when you choose to
verify, or explicitly request the desired scope from the agent. Implementation
and PR creation do not require these operations; record what was not run.

If a branch protection rule or ruleset for `main` requires the old `native`
or `screenshots` pull request checks, remove those requirements before
merging this change. The release gate still requires both platforms to pass.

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
    Auth --> Plan["Linux planning and tooling<br/>Full verification"]
    Plan --> Mac["macOS checks<br/>Optimized checks, DMG and source ZIP"]
    Plan --> Sim["iPhone simulator<br/>Full UI suite on two simulators"]
    Plan --> Phone["iPhone device<br/>Unsigned Release build"]
    Mac --> Gate["Release gate: native"]
    Sim --> Gate
    Phone --> Gate
    Gate -->|Success| Publish["GitHub Release<br/>Publish the Mac DMG and source ZIP"]
```

The tag sets the Mac and iPhone device build versions. After all checks
pass, CI publishes `Cockpit-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and
`Cockpit-Quellcode.zip` to GitHub Releases. The iPhone jobs verify the app
without signing or distributing it.

To retry a failed release, re-run the original tag workflow in GitHub
Actions. For a packaging check without publication, use the local commands
below.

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

All jobs run on GitHub-hosted runners. GitHub creates a fresh virtual machine
for each job using one of the two environments below. No local Mac runner or
Docker container needs to be running.

| Jobs | Runner |
| --- | --- |
| Tag authorization, planning, tooling, release gate and publication | `ubuntu-24.04` |
| macOS checks and packaging, iPhone simulator and device builds | `macos-26` (Apple Silicon) |

Release jobs build on fresh runners without restoring build caches.
The iPhone simulator job builds once, runs the full suite across two
disposable simulators, and retains logs and XCTest results for seven days
on failure.
