# Cockpit repository guide

Cockpit is a native Swift and SwiftUI application for macOS and iPhone. Each portfolio lives in a local SQLite database. Portfolio Performance (PP) XML is an interchange format. The reference release is pinned in `tools/oracle/upstream.json`.

## Workflow

1. Run `git status --short` and preserve existing work in the checkout. Divide independent work by module when using multiple agents. Agree on shared interfaces before changing them.
2. Read the scoped `AGENTS.md`, the [development guide](docs/DEVELOPMENT.md), and relevant [comparison evidence](src/reference/README.md).
3. Before changing financial rules or import behavior, consult the pinned PP source under `work/pp-<version>` (version and source revision in `tools/oracle/upstream.json`). Use the original JAR identified by the pin to obtain independent reference values.
4. During implementation, use `python3 tools/dev.py check --affected` or focused module/view checks. Reuse the worktree and SwiftPM cache; avoid routine clean builds, release builds, or repeating the full gate after each edit. Follow the ownership plan for contributor instructions and other high-risk changes. Plan product features for both platforms. Put shared behavior in the package and give each platform an equivalent workflow. Document any OS-specific exception with its scope and reason. Keep platform-only code in its owning target. Use the platform plan in `factory/ownership.json`: shared code verifies both apps; platform-only changes verify only that app.
5. At completion, run `python3 tools/dev.py verify` for the affected apps. It uses the same platform ownership as CI: Mac-only changes verify macOS, iPhone-only changes run the simulator tests and device build, and shared changes verify both. Add `--open` when you will visibly exercise an affected Mac workflow with an isolated database; it cannot start the Mac app for an iPhone-only scope. Exercise affected workflows on both apps for shared changes. Use repository-relative paths to isolate the current change from unrelated worktree edits, or `--base origin/main` for a committed branch. Repeat only checks affected by subsequent changes or unresolved failures. Use `tools/release-native.py` for release candidates. Report the changed areas, checks and results, and outstanding findings. Record only the scope actually verified.
6. For UI changes, follow the [UI guidelines](docs/UI_GUIDELINES.md), reuse existing components and interaction patterns, and document new shared patterns there. Include the completed UI checklist in the change report or PR description.

```sh
python3 tools/dev.py check --affected
python3 tools/dev.py check --modules io,persistence
python3 tools/dev.py check --views
python3 tools/dev.py verify
```

## Ownership

[factory/ownership.json](factory/ownership.json) is the authoritative path-to-module, guide, risk and check mapping. Use `python3 tools/affected-checks.py --ci` to see which apps and macOS checks the change selects.

[factory/ownership.json](factory/ownership.json) maps repository paths to modules, guides, checks, and CI risk. Run `python3 tools/affected-checks.py --validate` after introducing a new path and `python3 tools/affected-checks.py --base origin/main` to select checks. High-risk changes require the full gate. Read the guide returned by the owning module.

## Data and language

- Write identifiers, source copy, and maintained documentation in English. Put German translations in localization resources. Preserve upstream identifiers, source document text, and persisted values.
- Represent financial values as decimal strings or scaled integers. Preserve PP metadata and references during XML interchange. Surface transformations the destination format cannot represent reliably.
- Keep private XML, databases, and test inputs under `.local/`. Keep temporary analysis in `work/experiments/<topic>/` and run output in `work/runs/<date>-<topic>/`. The pinned `work/pp-<version>` source is a retained reference dependency. Never put `.local/` or `work/` in a release archive or commit.
- Before removing completed experiments, promote reusable tools to `tools/`, reviewed public fixtures and comparisons to `src/reference/`, and local evidence to `.local/evidence/`. Preserve referenced bytes, hashes, and historical execution dates. See [workspace storage](docs/DEVELOPMENT.md#workspace-storage).
- Run portfolio checks and UI smoke tests with `src/reference/synthetic.xml`, the default for local runs and CI. Use the feature fixtures under `src/reference/` for specific workflows. Import into a separate database under `.local/` and export to a distinct path. Set `COCKPIT_EXAMPLE_XML` to check another PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands.
- The executable Swift checks also run with the Command Line Tools. The XCTest target requires full Xcode.

## Swift package instructions

Use [the folder map](docs/SOURCE_LAYOUT.md) to choose `src/Shared`, `src/macOS`, `src/iOS`, or `src/CLI`; put verification code under `tests/`. Keep the dependency direction in [Package.swift](Package.swift). Shared types and calculations belong in PortfolioCore. Import, storage, and provider targets depend on it independently. App and CLI targets compose those modules.

Place new Swift files in the feature or adapter directory that owns the behavior. SwiftPM discovers sources recursively. Feature directories and scoped AGENTS.md/README.md files are discovered automatically. Update the manifest for other new targets or resources; feature targets must never depend on peers. Preserve macOS 14 and iOS 17 deployment targets. Check shared targets on both platforms; keep AppKit and UIKit at their platform edges. Keep the Xcode application iPhone-only.
