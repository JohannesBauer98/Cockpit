# Cockpit repository guide

Cockpit is a native Swift and SwiftUI application for macOS. Each portfolio lives in a local SQLite database. Portfolio Performance (PP) XML is an interchange format. The reference release is pinned in `tools/oracle/upstream.json`.

## Workflow

1. Run `git status --short` and preserve existing work in the checkout. Divide independent work by module when using multiple agents. Agree on shared interfaces before changing them.
2. Read the scoped `AGENTS.md`, the [development guide](docs/DEVELOPMENT.md), and relevant [comparison evidence](reference/README.md).
3. Before changing financial rules or import behavior, consult the pinned PP source under `work/pp-<version>` (version and source revision in `tools/oracle/upstream.json`). Use the original JAR identified by the pin to obtain independent reference values.
4. Run the relevant checks, build the app, and exercise the affected workflow in the running app. Report the changed areas, checks and results, and outstanding findings. Record only the scope actually verified.
5. For UI changes, follow the [UI guidelines](docs/UI_GUIDELINES.md), reuse existing components and interaction patterns, and document new shared patterns there. Include the completed UI checklist in the change report or PR description.

```sh
python3 tools/check-native.py
python3 native/UITests/check.py
python3 -m unittest discover -s tools -p 'test_native_release.py'
python3 tools/build-native.py
```

## Ownership

[factory/ownership.json](factory/ownership.json) is the authoritative path-to-module, guide, risk and check mapping. Use `python3 tools/affected-checks.py --matrix` for the affected gate.

[factory/ownership.json](factory/ownership.json) maps repository paths to modules, guides, checks, and CI risk. Run `python3 tools/affected-checks.py --validate` after introducing a new path and `python3 tools/affected-checks.py --base origin/main` to select checks. High-risk changes require the full gate. Read the guide returned by the owning module.

## Data and language

- Write identifiers, source copy, and maintained documentation in English. Put German translations in localization resources. Preserve upstream identifiers, source document text, and persisted values.
- Represent financial values as decimal strings or scaled integers. Preserve PP metadata and references during XML interchange. Surface transformations the destination format cannot represent reliably.
- Keep private XML, databases, and test inputs under `.local/`. Keep temporary analysis in `work/experiments/<topic>/` and run output in `work/runs/<date>-<topic>/`. The pinned `work/pp-<version>` source is a retained reference dependency. Never put `.local/` or `work/` in a release archive or commit.
- Before removing completed experiments, promote reusable tools to `tools/`, reviewed public fixtures and comparisons to `reference/`, and local evidence to `.local/evidence/`. Preserve referenced bytes, hashes, and historical execution dates. See [workspace storage](docs/DEVELOPMENT.md#workspace-storage).
- Run portfolio checks and UI smoke tests with `reference/synthetic.xml`, the default for local runs and CI. Use the feature fixtures under `reference/` for specific workflows. Import into a separate database under `.local/` and export to a distinct path. Set `COCKPIT_EXAMPLE_XML` to check another PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands.
- The executable Swift checks also run with the Command Line Tools. The XCTest target requires full Xcode.
