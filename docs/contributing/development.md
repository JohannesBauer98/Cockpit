# Development

Run commands from the repository root. Use macOS with Swift 6.1 or newer,
Apple Command Line Tools or Xcode, and Python 3. The scripts use the SDK of
the active developer tools. Use `DEVELOPER_DIR` to select another installed
toolchain for one command. The Mac app targets macOS 14 or later. Use full
Xcode with iOS support for the [iPhone app](../../src/iOS/README.md).

## Manual execution policy

The [repository execution policy](../../AGENTS.md#workflow) is authoritative.
Commands below are manual entry points. Source-only checks are available with
`python3 tools/dev.py inspect`; this does not evaluate the SwiftPM manifest,
compile Swift, launch apps, or run tests.

## Build and open an isolated session

```sh
python3 tools/dev.py open
```

`dev.py open` builds a debug app at `.local/dev/Cockpit.app` and opens a new instance with a fresh `.local/smoke.*` data directory, printed on launch. Use `--data-directory "$PWD/.local/<directory>"` to reuse a development session. `dev.py build` only builds. Development output stays separate from release bundles in `dist/`.

Import `src/reference/fixtures/synthetic.xml` or another fixture under `src/reference/`. From **New Portfolio File …**, create a SQLite database in the isolated directory, then choose **File → Import PP XML …** and select that fixture. Keep exported XML and database backups in separate files. The app's live portfolio directory is `~/Library/Application Support/Cockpit/Portfolios/`.

For a standalone Mac smoke test, use `python3 tools/dev.py smoke`. It builds
and opens an isolated session. When you finish checking the app, press Enter
in the terminal to quit that instance. You can also close the window or
interrupt the runner with Ctrl-C. Resolve any pending confirmation in Cockpit
if it asks before quitting.

## Portfolio operations and diagnostics

Use the apps for portfolio operations and the native check suite for repeatable
diagnostics. XML conversion and live provider queries use the app workflows.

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
reference evidence describes the tools and checkout used in its original run.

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
dependency. Add a required `desktopFeatureDependencies` row in `Package.swift`
and list the directly used targets, including any portable state target.
Follow the [desktop dependency rules](architecture.md#desktop-feature-dependencies).
Compose the Mac screen in AppShell and add the equivalent iPhone workflow in
CockpitPhoneUI. Pass `DocumentReading` or `DocumentEditing` to new state and
use a test double for focused checks. Put shared workflow state in
FeatureState, value formatting and editor rules in AppPresentation, and shared
charts in AppCharts. Keep generic Mac controls in DesignSystem, domain-aware
editors in DesktopComponents, and financial rules in Core. See the
[change recipes](recipes.md) for importers, widgets and providers.

Keep feature behavior out of `AppModel`. New and migrated features receive
focused dependencies from AppShell and must not depend directly on
`AppInterface`. For migrations, move shared controls to focused inputs before
removing the feature's direct edge. The [migration plan](../plans/architecture-readiness.md#next-migrations-eight-direct-consumers)
lists the remaining consumers and suitable manual checks.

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
  or see the [GitHub-hosted release runners](../../.github/WORKFLOWS.md#ci-runners).
- [Find or clean up local files](workspace-storage.md).
