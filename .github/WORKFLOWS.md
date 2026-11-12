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
Use the [local visual verification guide](../docs/DEVELOPMENT.md#local-screenshot-scenes)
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

To test packaging without publishing, choose a branch in **Run workflow**, select `mode: package`, `platform: macos` and `runner: self-hosted`, and leave `release_tag` empty. See the [development guide](../docs/DEVELOPMENT.md) for runner requirements and local verification.
