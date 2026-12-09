# Continuous integration and releases

- [Cockpit issues](workflows/cockpit-issues.yml) refines issues, records approval
  and starts a separate review run for each published factory draft.
- [Cockpit PR review](workflows/cockpit-review.yml) checks the affected platforms
  and posts an independent review on the PR. Select `main` and enter the PR number.
- [Cockpit PR issue status](workflows/cockpit-pr-status.yml) synchronizes linked
  issue status for pull requests targeting `main` and pushes to `main`.
- [Assign new issues and pull requests](workflows/default-assignee.yml) assigns
  newly opened issues and pull requests to Johannes.

See the [factory workflow and runner setup](../docs/contributing/software-factory.md)
and [local verification commands](../docs/contributing/verification.md).

## Distribute a build manually

Release packaging, Store uploads and GitHub release publication are manual.
For earlier tags built through Actions, consult the runbook at the tagged revision.

For a local archive, open `src/iOS/CockpitPhone.xcodeproj` or
`src/macOS/CockpitStore.xcodeproj`, select its shared scheme and a generic
destination, and set the version and build in its `.xcconfig`. Choose a build
number higher than the last uploaded build for that platform. Use **App Store
Connect** distribution in Xcode Organizer.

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

| Operation | Runner |
| --- | --- |
| Issue definition, linked issue updates, Python tooling checks, review and publication | GitHub-hosted Linux |
| Implementation and affected macOS or iPhone suites | Existing local Mac runner or the configured platform labels. See [setup](../docs/contributing/software-factory.md#one-time-mac-runner-setup). |

Keep release signing and Store API credentials separate from runners that execute PR code.
