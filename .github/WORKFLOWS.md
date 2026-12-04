# Continuous integration and releases

The [macOS release workflow](workflows/macOS.yml) builds a release when
`JohannesBauer98` pushes a new `vMAJOR.MINOR.PATCH` tag for a commit on `main`.
Every build, upload, and publish job checks the original GitHub actor and
the account that started the current attempt. The workflows authorize only
`JohannesBauer98` in this repository. Manual dispatches use the workflow
from `main`.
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

As `JohannesBauer98`, push an unused version tag on a commit from `main`
that includes the release workflow. Use the tag trailer below to coordinate
the iPhone, Mac App Store, and direct Mac releases.

```sh
git fetch origin main
git tag -a v0.5.7 origin/main -m "Cockpit Portfolio 0.5.7" -m "Cockpit-Store-Release: coordinated"
git push origin refs/tags/v0.5.7
```

```mermaid
flowchart TD
    Tag["New vMAJOR.MINOR.PATCH tag<br/>pushed by the owner"]
    Tag --> Auth["Authorize the tag and resolve its commit on main"]
    Auth --> Plan["Planning and tooling<br/>Full verification"]
    Plan --> Mac["macOS checks<br/>Optimized checks, DMG and source ZIP"]
    Mac --> Gate["Release gate: native"]
    Gate -->|Direct release| Publish["GitHub Release<br/>Publish the Mac DMG and source ZIP"]
    Gate -->|Coordinated release| Draft["GitHub Release draft<br/>Mac DMG and source ZIP"]
    Gate -->|Coordinated release| Store["App Store Connect<br/>Upload builds and prepare Store versions"]
    Store --> Review["Apple review and Store publication"]
    Draft --> Finalize["Publish the verified GitHub draft"]
    Review --> Finalize
    Finalize --> Website["Download page picks up the published DMG"]
```

The tag sets the app version. After the native release gate, CI packages
`Cockpit-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and `Cockpit-Quellcode.zip`.
For a coordinated release, CI stages those files in a GitHub Release draft,
uploads both Store builds, and prepares their App Store versions. The
website continues to show the last published DMG during App Review. For a
direct release, omit the trailer while `COCKPIT_APP_STORE_UPLOAD` is unset
or false. CI publishes the GitHub release after the native checks.
For iPhone test coverage, run
`python3 tools/dev.py verify --platform iphone` locally or start the manual
workflow below.

## Upload builds to App Store Connect

The [App Store Connect upload workflow](workflows/app-store-connect.yml) archives
the `CockpitPhone` and `CockpitStore` schemes in Release configuration and uses
Xcode automatic signing and upload. It runs on GitHub-hosted `macos-26` runners
with the installed Xcode. The iPhone app targets iOS 17 and later. The Mac app
targets Apple Silicon Macs on macOS 14 and later and uses App Sandbox.
See [Apple's command-line distribution walkthrough](https://developer.apple.com/videos/play/wwdc2021/10204/)
and the [runner's Xcode inventory](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md#xcode).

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
   branch `main` and tags matching `v*.*.*`. Store the three Apple secrets
   only in this environment. Remove any copies from repository Actions
   secrets once the environment contains the values. If environment secrets
   are unavailable, leave automated Store uploads disabled.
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
App Store Connect upload → Run workflow** as the repository owner and choose
`main` and `both`, `iphone`, or `macos`. To build the selected commit on
`main`, enter a `MAJOR.MINOR.PATCH` version and leave the tag empty. To upload
an existing release, enter its tag and leave the version empty. The commit
must contain the selected project's sources with the bundle ID above.
You can also start the workflow from the repository root.

```sh
gh workflow run app-store-connect.yml --ref main -f version=0.5.7 -f platform=both
```

Set the repository Actions variable `COCKPIT_APP_STORE_UPLOAD` to `true` if
every new version tag should use the coordinated release process. The
`Cockpit-Store-Release: coordinated` tag trailer enables it for a single
release. Manual dispatches default to `upload` for TestFlight builds. Select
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

The Xcode export uses the standard App Store Connect method. You can promote
the same build you tested internally to App Review. For Mac TestFlight, use a
copy of a test portfolio to exercise opening a file outside the sandbox,
saving an edit, and reopening it after quitting. See the
[portfolio guide](../docs/guides/portfolios.md) for backups between installations.

For a local archive, open `src/iOS/CockpitPhone.xcodeproj` or
`src/macOS/CockpitStore.xcodeproj`, select its shared scheme and a generic
destination, and set the version and build in its `.xcconfig`. Choose a build
number higher than the last uploaded build for that platform. Use **App Store
Connect** distribution in Xcode Organizer.

### Publish a coordinated release

After Apple approves the selected builds, release both platform versions from
App Store Connect. Verify each product listing shows the intended version in
the target storefront. The optional status workflow uses the existing App
Store Connect environment and reports the state for each platform:

```sh
gh workflow run app-store-connect.yml --ref main -f tag=v0.5.7 -f platform=both -f operation=inspect-version
gh release view v0.5.7 --json isDraft,assets
```

Confirm the draft contains the versioned DMG and the matching source ZIP.
Then publish the draft as the latest release:

```sh
gh release edit v0.5.7 --draft=false --latest
```

Open the [German and English download pages](../src/website/README.md#downloads)
and verify the displayed version and DMG URL. Public GitHub release metadata
updates the pages after publication. Publish a new website build when
changing the embedded fallback release, bilingual highlights, or Store cards.

## Run the iPhone checks on demand

The [manual iPhone workflow](workflows/iOS-iPhone.yml) runs from `main` on
GitHub-hosted macOS when `JohannesBauer98` starts it. It runs simulator checks and
unsigned device builds independently of the release gate. Choose the inputs
below.

- `ref`: the branch, tag or commit to check. A `vMAJOR.MINOR.PATCH` tag also
  sets the device app version.
- `checks`: `both` (default), `simulator` for the full UI suite on two
  disposable simulators, or `device` for the unsigned device build.
- `configuration`: `Release` (default) or `Debug` for the device build.

```sh
gh workflow run iOS-iPhone.yml --ref main -f ref=v0.5.0
gh workflow run iOS-iPhone.yml --ref main -f ref=main -f checks=simulator
```

To retry a failed release as `JohannesBauer98`, re-run the original tag
workflow in GitHub Actions. A re-run uses the workflow from the tagged
commit. For a release that predates the GitHub-hosted runner policy, push an
unused version tag on a commit that includes the updated workflow.

## Build an existing tag

On GitHub, open **Actions → Manual macOS build for an existing tag → Run workflow**,
keep the branch set to `main`, and enter an existing version tag such as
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

| Workflow | Runner |
| --- | --- |
| Version-tag release | GitHub-hosted `macos-26` for macOS checks and the DMG, and `ubuntu-24.04` for authorization, planning, tooling, the release gate and publication. |
| App Store Connect upload | GitHub-hosted `macos-26` for signing and upload and `ubuntu-24.04` for source authorization. |
| Manual macOS and iPhone builds | GitHub-hosted `macos-26`. |

Before changing repository visibility, remove the existing self-hosted runner
under **Settings → Actions → Runners**. Under **Settings → Actions → General**,
use read-only defaults for the workflow token and require approval for all
external contributors' fork workflows. Keep write access limited to
`JohannesBauer98` and review collaborators, deploy keys, and GitHub Apps.
Protect `main` and restrict creation, updates and deletion of release tags
to that account using repository rulesets. Review existing Actions logs,
artifacts and releases before changing visibility.
[GitHub Actions security](https://docs.github.com/en/actions/reference/security/secure-use)
· [Repository rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository)

Workflows check out the sources without restoring build caches.
The manual iPhone simulator job builds once, runs the full suite across two
disposable simulators, and retains logs and XCTest results for seven days
on failure.
