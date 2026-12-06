# Development

Run commands from the repository root. Use macOS with Swift 6.1 or newer,
Apple Command Line Tools or Xcode, and Python 3. The scripts use the SDK of
the active developer tools. Use `DEVELOPER_DIR` to select another installed
toolchain for one command. The Mac app targets macOS 14 or later. Use full
Xcode with iOS support for the [iPhone app](../../src/iOS/README.md).

## Manual execution policy

Tests, builds, verification, simulator sessions, screenshots, and PP oracle
runs are opt-in. Run a command yourself or explicitly ask the agent to run
the operation you want. Implementing a feature, fixing a bug, committing, or
creating a PR does not start checks during the work or at completion. Agents
should report unexecuted checks without stopping to ask for routine approval.
This policy also applies to the command examples in scoped guides. Approving
a factory implementation or requesting review through the
[software factory](software-factory.md) also requests the full suites for the affected platforms
and the comparison evidence for the candidate.

An explicit test request includes compiling its test products; a build
request includes the build's registry, architecture, and bundle checks.
It does not include unrelated suites. Keep test code and screenshot scenes
current during implementation. Source generators may update tracked source
when needed for the change, but must not trigger builds or verification.
Release CI still runs after the owner pushes a new version tag.

## Build and open an isolated session

```sh
python3 tools/dev.py open
```

`dev.py open` builds a debug app at `.local/dev/Cockpit Portfolio.app` and opens a new instance with a fresh `.local/smoke.*` data directory, printed on launch. Use `--data-directory "$PWD/.local/<directory>"` to reuse a development session. `dev.py build` only builds. Development output stays separate from release bundles in `dist/`.

Import `src/reference/fixtures/synthetic.xml` or another fixture under `src/reference/`. From **New Portfolio File …**, create a SQLite database in the isolated directory, then choose **File → Import PP XML …** and select that fixture. Keep exported XML and database backups in separate files. The app's live portfolio directory is `~/Library/Application Support/Cockpit/Portfolios/`.

For a standalone Mac smoke test, use `python3 tools/dev.py smoke`. It builds
and opens an isolated session. When you finish checking the app, press Enter
in the terminal to quit that instance. You can also close the window or
interrupt the runner with Ctrl-C. Resolve any pending confirmation in Cockpit
if it asks before quitting.

## Portfolio operations and diagnostics

Use the apps for portfolio operations and the native check suite for repeatable
diagnostics. The former `PortfolioCLI` executable has been removed; there is no
standalone terminal interface for XML conversion or live provider queries.

| Task | Entry point |
| --- | --- |
| Import or export PP XML | Mac File menu or iPhone transfer workflows, using a separate database and export destination |
| Validate XML parsing, round trips and SQLite storage | `python3 tools/dev.py check --modules io,persistence`, using `src/reference/fixtures/synthetic.xml` by default |
| Verify provider parsing, search and quote behavior | `python3 tools/dev.py check --modules market` |
| Fetch live historical or latest quotes | The security quote workflows in either app |
| Search an online security provider | Online search in the securities directory on Mac and iPhone |

The native checks exercise shared libraries directly. Provider fixtures and simulated
transport do not establish live service availability. Use an isolated app session
for live checks and record the provider and actions actually exercised. Historical
reference evidence can still name the removed executable used in its original run.

## Implement a change

1. Check `git status --short` and read the closest `AGENTS.md`. Use the
   [source layout](architecture.md#source-layout) to find the owning target.
2. For changes to financial or format behavior, consult the pinned PP source
   and existing [independent results](verification.md#reproduce-original-comparisons).
   Record any missing oracle comparison as pending; run it only on request.
3. Put common state, commands and presentation data in shared targets. Give
   Mac and iPhone equivalent workflows or document the platform limitation.
4. Maintain the relevant test cases and review the diff. Do not execute tests,
   builds, app launches, or verification unless explicitly requested.
5. Hand over the implementation with the changed areas, outstanding findings,
   and the scope actually checked. State when tests and builds were not run;
   verification is not a prerequisite for completion or PR creation.

When you choose to test or verify, these commands remain available:

```sh
python3 tools/dev.py check --affected
python3 tools/dev.py verify
```

For a requested visible workflow check, use separate databases and the public
fixture. Record the paths, actions, and results. `verify --open` includes a
visible Mac check when macOS is in scope.

Build caches live under `.local/swift` per checkout. Reuse the worktree and
its caches; keep writable SwiftPM scratch directories separate between
worktrees. Use `dev.py build` for development builds; `build-mac.py`
defaults to an optimized release build for packaging. See [Verification](verification.md)
for selectors and what each check establishes, and [Developer commands](../../tools/README.md)
for individual commands.

## Add a feature

Create a PascalCase feature directory under `src/macOS/CockpitApp/Features/`
with State, Views and a local guide. Add a smoke suite under
`tests/macOS/ViewChecks/`. SwiftPM discovers the feature target and test
dependency. Compose the Mac screen in AppShell and add the equivalent iPhone
workflow in CockpitPhoneUI. Pass DocumentReading/DocumentEditing to new state
and use a test double for focused checks. Put shared workflow state in
FeatureState, value formatting and editor rules in AppPresentation, and shared
charts in AppCharts. Keep Mac layout in DesignSystem and financial rules in Core.

Existing screens use AppInterface's compatibility FeatureModel; its callback bindings live in AppShell/AppComposition.swift. Do not put feature behavior into AppModel or grow the compatibility bridge for new features. Source builds and view checks validate application boundaries before compiling.

## Related tasks

- Design and review an interface using the [UI guidelines](ui-guidelines.md),
  [component catalog](ui-components.md)
  and [workflow coverage](workflow-coverage.md).
- [Capture screenshots](screenshots.md) with synthetic data.
- [Regenerate the Mac application icon](../../tools/README.md) after changing
  the [renderer](../../tools/cockpit_tools/macos/icon.swift) or its
  [generator](../../tools/cockpit_tools/macos/icon.py). The build checks the
  generated assets in `src/macOS/Resources/`.
- [Build a release candidate](../../.github/WORKFLOWS.md#package-a-local-release-candidate)
  or see the [release runner settings](../../.github/WORKFLOWS.md#ci-runners).
- [Find or clean up local files](workspace-storage.md).
