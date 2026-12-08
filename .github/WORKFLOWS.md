# Continuous integration and releases

- [Cockpit issues](workflows/cockpit-issues.yml) refines issues, records approval
  and starts a separate review run for each published factory draft.
- [Cockpit PR review](workflows/cockpit-review.yml) checks the affected platforms
  and posts an independent review on the PR. Select `main` and enter the PR number.
- [Cockpit iPhone tests](workflows/cockpit-iphone.yml) runs a standalone
  simulator suite, unsigned device build, or both for a selected revision.

See the [development and release diagram and runner setup](../docs/contributing/software-factory.md).

[Cockpit release](workflows/macOS.yml) builds both Store apps and the direct
Mac download when the owner pushes a new version tag on a commit from `main`.
Scheduled runs of this same workflow publish eligible drafts. Manual operations
on `main` support Store retries, draft recovery and rebuilding an existing tag.

## Line coverage on pull requests and release tags

Each opened, reopened or updated pull request gets one bot comment with the
percentage of changed executable lines exercised at the PR head and links to
uncovered lines. Git supplies the added or modified line ranges relative to
the merge base. The base revision is never built for coverage. A new push
cancels the superseded run.

Only suites that can measure the changed source files run. Shared Swift uses
both macOS and iPhone, platform-specific Swift uses its own platform, Python
tools use the tooling tests, and website JavaScript uses Node test discovery.
Each selected suite runs its regular tests so a hit from another feature in
that suite still counts. Only lines in the diff enter its PR artifact. Docs,
test-only edits, pure renames and deletions have no executable additions in
scope and skip measurement. The comment then shows N/A. A missing selected
suite produces an incomplete result. The PR report artifact is kept for seven
days.

Pushing a new release tag matching `vMAJOR.MINOR.PATCH` runs all four suites
once against the tagged commit. The **Line coverage** run publishes overall
line coverage and counts by area in the job summary. The
`release-coverage-report` artifact contains the commit, tag and counts for
90 days (subject to the repository retention limit). Missing results are
listed in the summary and suppress the overall percentage. This workflow
runs independently of release publication.

Both modes count each executable line once across platforms. The measured
scope includes instrumented Swift app sources under `src/Shared`, `src/macOS`
and `src/iOS` (excluding the preview host), Python under `tools` and JavaScript
under `src/website/out`. A separate default-branch workflow updates PR comments
with a write token. Fork code runs only on GitHub-hosted measurement runners.
GitHub may require approval for fork runs or withhold them pending merge
conflict resolution. Coverage is informational with no required minimum.

## Start a release

As `JohannesBauer98`, push an unused version tag on a commit from `main`
that includes the release workflows.

```sh
git fetch origin main
git tag -a v0.5.8 origin/main -m "Cockpit Portfolio 0.5.8"
git push origin refs/tags/v0.5.8
```

```mermaid
flowchart TD
    Tag["New vMAJOR.MINOR.PATCH tag<br/>pushed by the owner"]
    Tag --> Auth["Authorize the tag and resolve its commit on main"]
    Auth --> Plan["Planning and tooling<br/>Full verification"]
    Plan --> Mac["macOS checks<br/>Optimized checks, DMG and source ZIP"]
    Mac --> Gate["Release gate: native"]
    Gate --> Store["App Store Connect<br/>Upload both builds and prepare Store versions"]
    Store --> Review["Apple review and Store publication"]
    Store --> Draft["GitHub Release draft<br/>Mac DMG and source ZIP"]
    Draft --> Finalize["Scheduled release check publishes the verified draft"]
    Review --> Finalize
    Finalize --> Website["Download page picks up the published DMG"]
```

The tag sets the app version. CI packages
`Cockpit-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and `Cockpit-Quellcode.zip`.
After the native release gate, CI uploads both Store builds and prepares
their App Store versions, then stages the DMG and ZIP in a GitHub Release
draft. The website shows the last published DMG during App Review. For
iPhone test coverage, run
`python3 tools/dev.py verify --platform iphone` locally or start the manual
workflow below.

## Upload builds to App Store Connect

The [release workflow](workflows/macOS.yml) archives
the `CockpitPhone` and `CockpitStore` schemes in Release configuration and uses
Xcode automatic signing and upload. The iPhone archive uses the iOS 27 SDK
on the GitHub-hosted `xcode-27` runner and targets iOS 17 and later. The Mac
archive uses `macos-26` and targets Apple Silicon Macs on macOS 14 and later
with App Sandbox.
See [Apple's command-line distribution walkthrough](https://developer.apple.com/videos/play/wwdc2021/10204/)
and the Xcode inventories for [iPhone builds](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md#xcode)
and [Mac builds](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md#xcode).

### Set up Apple and GitHub once

1. Use the **Cockpit Portfolio App** record in App Store Connect with
   bundle ID `de.cockpit-portfolio`. Both Xcode projects use that explicit
   App ID. The record has iOS and macOS platform versions. Select the matching
   platform when managing builds, TestFlight, or App Review.
   [Add platforms](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/)
2. In App Store Connect, open **Users and Access → Integrations → App Store
   Connect API → Team Keys**. Have the Account Holder request API access if
   needed. Create a dedicated team API key with the **Admin** role for automatic
   distribution signing, record its **Key ID** and **Issuer ID**, and download
   `AuthKey_*.p8`. The download is available once. Team keys can access all apps
   in the account according to their role. [Apple API setup](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/)
   · [Cloud signing permissions](https://developer.apple.com/videos/play/wwdc2021/10204/)
3. In the GitHub repository, open **Settings → Environments** and create
   `app-store-connect`. Under **Deployment branches and tags**, allow the
   branch `main` and the version tags. Store the three Apple secrets in this
   environment. The Store jobs can also use repository Actions secrets during migration.
   Remove repository copies once the environment contains the values.
   Configure the environment before pushing the next release tag.
   [GitHub environment availability](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
4. Under **Settings → Secrets and variables → Actions → Variables**, add the
   repository variable `APPLE_DEVELOPMENT_TEAM`. Use the 10-character Team ID
   shown in **Membership details** in your Apple Developer account.
   [Find your Team ID](https://developer.apple.com/help/glossary/team-id/)

| Actions secret | Value |
| --- | --- |
| `APP_STORE_CONNECT_KEY_ID` | Key ID of the team API key |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID shown in App Store Connect |
| `APP_STORE_CONNECT_PRIVATE_KEY` | Full contents of `AuthKey_*.p8`, including the `BEGIN` and `END` lines |

Keep the `.p8` in a secure location outside the repository. Xcode uses it on
the runner to request signing assets and upload the archive. If Xcode reports
that it cannot create an iOS development provisioning profile because the team
has no devices, register a development iPhone for that team and retry.

### Start or retry an upload

Merge the workflow and both Xcode projects to `main`. Open **Actions →
Cockpit release → Run workflow** as the repository owner and choose
`main` and `both`, `iphone`, or `macos`. To build the selected commit on
`main`, enter a `MAJOR.MINOR.PATCH` version and leave the tag empty. To upload
an existing release, enter its tag and leave the version empty. The commit
must contain the selected project's sources with the bundle ID above.
You can also start the workflow from the repository root.

```sh
gh workflow run macOS.yml --ref main -f operation=upload -f version=0.5.7 -f platform=both
```

For an internal-only iPhone build, select `testflight-internal` on `main`, enter
the version and leave the tag empty. This operation always targets iPhone.
The `cockpit-macos-release` runner archives the dispatch commit using its
installed development identity and provisioning profile for `de.cockpit-portfolio`.
Its signed-in Xcode account uploads with `testFlightInternalTestingOnly` enabled.
Keep the runner online with its signing keychain available, and renew its
development profile in Xcode before expiration.

```sh
gh workflow run macOS.yml --ref main -f operation=testflight-internal -f version=0.5.10
```

Choose `upload` for a standard TestFlight upload. The default `inspect-version` reads Store status. Select
`upload-and-prepare-version` for both operations, `prepare-version` to
create missing version records with manual publication, or
`inspect-version` to read the current Store status. Use `prepare-version`
after a successful upload to resume without rebuilding.

The tag or manual version input supplies the marketing version. Each attempt
assigns a UTC time-based build number and uploads are queued per platform,
so a retry can upload a fresh build for the same version. The Actions summary
reports the version and build number after Xcode completes the upload. Check **TestFlight → Build
Uploads** for Apple's subsequent processing status. If Apple has closed a
version for new uploads, create a higher version tag.
[Apple's build upload guide](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)

### Distribute the processed build

1. **Internal TestFlight.** In App Store Connect, open **Cockpit Portfolio App →
   TestFlight**, select the uploaded platform, and answer any export compliance
   questions for the build.
   Create an internal group, add the App Store Connect users who will test,
   and add the processed build to that group. When creating the group, you can
   enable automatic distribution if every eligible upload should reach it.
   [Add internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)
   · [Export compliance](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance)
2. **App Store release.** For each platform you plan to release, open or create
   the App Store version matching the tag, select the processed build, and
   complete the listing, screenshots, app privacy, age rating, pricing and
   availability, and review information. Select **Manually release this
   version**, submit it to App Review, and click **Release This Version** after
   Apple approves it. Complete the [trader status declaration](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
   if distributing in the EU.
   [Submit an app](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app)
   · [Release after approval](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option)

Standard uploads use the App Store Connect export method. You can promote
the same build you tested internally to App Review. For Mac TestFlight, use a
copy of a test portfolio to exercise opening a file outside the sandbox,
saving an edit, and reopening it after quitting. See the
[portfolio guide](../docs/guides/portfolios.md) for backups between installations.

For a local archive, open `src/iOS/CockpitPhone.xcodeproj` or
`src/macOS/CockpitStore.xcodeproj`, select its shared scheme and a generic
destination, and set the version and build in its `.xcconfig`. Choose a build
number higher than the last uploaded build for that platform. Use **App Store
Connect** distribution in Xcode Organizer.

### Monitor publication

After Apple approves the selected builds, release both platform versions from
App Store Connect. Scheduled runs of the release workflow check their Store states twice
an hour. Once both are available, it verifies the draft's tag and its two
release assets, publishes it, and records the publication in the run summary.
Published release metadata updates the download version, DMG, version
history, and Store links on both website languages.

```sh
gh run list --workflow macOS.yml --branch v0.5.8
gh release view v0.5.8 --json isDraft,assets,url
gh run list --workflow macOS.yml --event schedule
```

Use `inspect-version` for a read-only Store status check. To check for
availability immediately and publish the draft if both Store versions are
available, choose the release workflow’s manual publish operation for the tag.

```sh
gh workflow run macOS.yml --ref main -f tag=v0.5.8 -f platform=both -f operation=inspect-version
gh workflow run macOS.yml --ref main -f operation=publish -f tag=v0.5.8
```

If the native gate passed but the draft was never staged, recover the
verified DMG and ZIP from the original tag run. Check the Store uploads
before recovering. If needed, use the manual Store operation with the same
tag to complete them. Then pass the native run ID to publication:

```sh
gh workflow run macOS.yml --ref main -f operation=publish -f tag=v0.5.8 -f recover-native-run=RUN_ID
```

Recovery verifies the existing tag, source commit, and native gate, and
stages the archived files. The Store publication gate still applies.

Open the [German and English download pages](../src/website/README.md#downloads)
and verify the displayed version, DMG URL, and Store links. Publish a new
website build when changing the embedded fallback release or bilingual
highlights.

## Run the iPhone checks on demand

The owner starts [Cockpit iPhone tests](workflows/cockpit-iphone.yml) from `main`
on the configured local iPhone runner. It runs
simulator checks and unsigned device builds independently of the release gate.
Choose the inputs below.

- `ref`: the branch, tag or commit to check. A `vMAJOR.MINOR.PATCH` tag also
  sets the device app version.
- `checks`: `both` (default), `simulator` for the full UI suite on two
  disposable simulators, or `device` for the unsigned device build.
- `configuration`: `Release` (default) or `Debug` for the device build.

```sh
gh workflow run cockpit-iphone.yml --ref main -f ref=v0.5.0
gh workflow run cockpit-iphone.yml --ref main -f ref=main -f checks=simulator
```

To retry a failed release as `JohannesBauer98`, re-run the original tag
workflow in GitHub Actions. A re-run uses the workflow from the tagged
commit. For a release that predates the GitHub-hosted runner policy, push an
unused version tag on a commit that includes the updated workflow.

## Build an existing tag

On GitHub, open **Actions → Cockpit release → Run workflow**,
select `package` on `main` and enter an existing version tag such as
`v0.5.4`. `JohannesBauer98` can start the build on GitHub-hosted macOS. It
uploads the DMG and source ZIP as a single Actions artifact for inspection.
Use the [tag workflow](#start-a-release) for publication.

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
| Internal-only iPhone upload from main | Dedicated Mac with the `cockpit-macos-release` runner label and the installed signing identity |
| Release packaging and standard Store uploads | Hosted `macos-26` for macOS and `xcode-27` for iPhone by default. To use separately trusted release runners, set `COCKPIT_RELEASE_MACOS_RUNNER` and/or `COCKPIT_RELEASE_IOS_RUNNER` to their existing labels. |
| Release planning, Store status and GitHub publication | GitHub-hosted Linux |

Keep release signing and Store API credentials separate from runners that execute PR code.
