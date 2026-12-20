# Cockpit repository guide

Cockpit is a native Swift and SwiftUI application for macOS and iPhone. Each portfolio lives in a local SQLite database. Portfolio Performance (PP) XML is an interchange format. The reference release is pinned in `tools/oracle/upstream.json`.

## Workflow

Tests, builds, verification, simulator runs, screenshot captures, and PP oracle runs are manual operations. Do not start them during implementation or at completion unless the user explicitly requests that operation. A feature, fix, commit, or PR request alone does not authorize them. The user may run the documented commands themselves. Do not interrupt implementation to request permission for routine checks; report what was not run. This policy applies to every scoped guide and command example in the repository. An explicitly requested operation includes its necessary build and validation prerequisites, but does not authorize unrelated checks or repeated runs after later edits.

Reading source, reviewing diffs, and maintaining test code remain part of implementation. Source generators may run only when needed to update tracked generated source for the requested change; they must not be used to start tests, builds, captures, or oracle runs.

1. Run `git status --short` and preserve existing work in the checkout. Divide independent work by module when using multiple agents. Agree on shared interfaces before changing them.
2. Read the scoped `AGENTS.md`, the [development guide](docs/contributing/development.md), and relevant [comparison evidence](src/reference/README.md).
3. Before changing financial rules or import behavior, consult the pinned PP source under `work/pp-<version>` (version and source revision in `tools/oracle/upstream.json`) and existing independent reference values. If new reference values are needed, document the pending comparison; execute the original JAR only when requested.
4. Plan product features for both platforms. Put shared behavior in the package and give each platform an equivalent workflow. Document any OS-specific exception with its scope and reason. Keep platform-only code in its owning target. Maintain relevant tests with the implementation without executing them automatically.
5. At completion, report the changed areas, any checks actually requested and performed, and outstanding findings. State explicitly when tests and builds were not run. Verification is not a condition for handing over the implementation or creating a PR. For a requested verification, select only the requested scope, reuse the worktree and SwiftPM cache, and avoid clean builds or duplicate checks. See the [verification guide](docs/contributing/verification.md) for manual commands and their platform coverage.
6. For UI changes, follow the [UI guidelines](docs/contributing/ui-guidelines.md), reuse existing components and interaction patterns, and document new shared patterns there. Include the completed UI checklist in the change report or PR description.
7. Open each draft PR with the completed [PR template](.github/PULL_REQUEST_TEMPLATE.md) in the creation request. Explain the problem, implemented change and affected scope, compare the previous and expected behavior for one concrete scenario, and identify pending checks. Add results for the reviewed commit after verification.
8. Before merging, check the PR title, description, and branch for a Multica link or issue key such as `JOHA-123`. For tickets originating in Multica, use the `cockpit-multica` skill to confirm the Cockpit project and route every merge through Cockpit Merge in Multica, even for a generic merge request. Never bypass that workflow with a direct GitHub or Git merge. If the workflow is unavailable, report the blocker. After the merge, confirm that GitHub shows the PR as merged and Multica shows the ticket as Done. Report any mismatch.

Manual commands (only when requested or run by the user):

```sh
python3 tools/dev.py check --affected
python3 tools/dev.py check --modules io,persistence
python3 tools/dev.py check --views
python3 tools/dev.py verify
```

## Data and language

- Write identifiers, source copy, and maintained documentation in English. Put German translations in localization resources. Preserve upstream identifiers, source document text, and persisted values.
- Represent financial values as decimal strings or scaled integers. Preserve PP metadata and references during XML interchange. Surface transformations the destination format cannot represent reliably.
- Keep private XML, databases, and test inputs under `.local/`. Keep temporary analysis in `work/experiments/<topic>/` and run output in `work/runs/<date>-<topic>/`. The pinned `work/pp-<version>` source is a retained reference dependency. Never put `.local/` or `work/` in a release archive or commit.
- When explicitly requested, run portfolio checks and UI smoke tests with `src/reference/fixtures/synthetic.xml`, the default for local runs and CI. Use the feature fixtures under `src/reference/` for specific workflows. Import into a separate database under `.local/` and export to a distinct path. Set `COCKPIT_EXAMPLE_XML` to check another PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands.
- The executable Swift checks also run with the Command Line Tools. The XCTest target requires full Xcode.

## Cockpit workspace cleanup

- Reuse SwiftPM and Xcode build directories and caches across tasks. Keep shared caches and DerivedData during routine cleanup. Skip directories used by active builds, tests, or app sessions.
- Before handing off a task, review its outputs in `work/experiments/`, `work/runs/`, and `.local/`. Remove disposable copies, one-off build products, and temporary logs, screenshots, and recordings once they are no longer needed for delivery, review, or diagnosis.
- Before removing completed experiments, promote reusable tools to `tools/`, reviewed public fixtures and comparisons to `src/reference/`, and local evidence to `.local/evidence/`. Preserve referenced bytes, hashes, and historical execution dates. See [workspace storage](docs/contributing/workspace-storage.md).
- Preserve portfolio databases, XML files, private inputs, the pinned PP source, release archives, and cleanup backups. Never delete an entire run or session directory just because it contains generated files.

## Swift package instructions

Use [the folder map](docs/contributing/architecture.md#source-layout) to choose `src/Shared`, `src/macOS`, or `src/iOS`; put verification code under `tests/`. Keep the dependency direction in [Package.swift](Package.swift). Shared types and calculations belong in PortfolioCore. Import, storage, and provider targets depend on it independently. App and check targets compose those modules.

Place new Swift files in the feature or adapter directory that owns the behavior. SwiftPM discovers sources recursively. Feature directories and scoped AGENTS.md/README.md files are discovered automatically. Update the manifest for other new targets or resources; feature targets must never depend on peers. Preserve macOS 14 and iOS 17 deployment targets. When platform verification is requested, include both platforms for shared targets unless the user narrows the scope; keep AppKit and UIKit at their platform edges. Keep the Xcode application iPhone-only.
