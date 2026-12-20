# Continuous integration and releases

- [Cockpit issues](workflows/cockpit-issues.yml) refines issues, records approval
  and publishes draft pull requests.
- [Cockpit PR issue status](workflows/cockpit-pr-status.yml) synchronizes linked
  issue status for pull requests targeting `main` and pushes to `main`.
- [Assign new issues and pull requests](workflows/default-assignee.yml) assigns
  newly opened issues and pull requests to Johannes.

See the [factory workflow and runner setup](../docs/contributing/software-factory.md)
and [local verification commands](../docs/contributing/verification.md).

## Distribute a build manually

The Mac App Store and the App Store for iPhone distribute the app. Store
uploads and GitHub source release publication are manual. For earlier tags
built through Actions, consult the runbook at the tagged revision.

For a local archive, open `src/iOS/CockpitPhone.xcodeproj` or
`src/macOS/CockpitStore.xcodeproj`, select its shared scheme and a generic
destination, and set the version and build in its `.xcconfig`. Choose a build
number higher than the last uploaded build for that platform. Use **App Store
Connect** distribution in Xcode Organizer.

Both Xcode apps use `dev.johannes-bauer.cockpit` for Debug and Release. Select
the App Store Connect record 6849798180 for that ID when distributing to TestFlight.
The legacy Store record (6843140192) uses `de.cockpit-portfolio`, including
the iPhone 0.5.11 (2536.1.4) TestFlight build. These installations have
separate app containers. Export any portfolios you need before removing
the old app. Check the bundle ID in the archive and in App Store Connect
before uploading. Do not change the archive identity to match the old record.
The standalone Mac build from `tools/build-mac.py` keeps its own identity
(`de.johannes.cockpit`) and preference migration.

## Stage a GitHub source release

From the repository root, use the existing, pushed version tag for the Store
builds. Archive the matching tracked sources and stage the source ZIP on
GitHub.

```sh
(
  set -e
  export GH_REPO=JohannesBauer98/Cockpit
  export RELEASE_TAG=v0.5.7
  export RELEASE_DIR=dist
  RELEASE_TAG_OBJECT=$(git rev-parse "refs/tags/$RELEASE_TAG")
  RELEASE_COMMIT=$(git rev-parse "$RELEASE_TAG^{commit}")
  export RELEASE_TAG_OBJECT RELEASE_COMMIT
  mkdir -p "$RELEASE_DIR"
  git archive --format=zip --prefix=Cockpit-Quellcode/ \
    --output="$RELEASE_DIR/Cockpit-Quellcode.zip" "$RELEASE_COMMIT" \
    LICENSE NOTICE README.md Package.swift src tests tools docs \
    ':(glob,exclude)**/xcuserdata/**'
  bash tools/stage-release.sh
)
```

In the GitHub draft, review the release notes and confirm that
`Cockpit-Quellcode.zip` is the only uploaded asset. After confirming the version
is available in both App Stores, add `<!-- cockpit-app-stores-published -->` on
its own line and publish the draft. The
[download pages](../src/website/README.md#downloads) use the marker for their
Store version labels.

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

Use these ad hoc signed packages for local verification. Both forms include
`macOS First Launch.txt`, copied from `docs/macos-first-launch.txt`, with the
**Open Anyway** steps for the local build.

## CI runners

| Operation | Runner |
| --- | --- |
| Issue definition, linked issue updates and draft PR publication | GitHub-hosted Linux |
| Approved implementation | Existing local Mac runner. See [setup](../docs/contributing/software-factory.md#one-time-mac-runner-setup). |

Keep release signing and Store API credentials separate from runners that execute PR code.
