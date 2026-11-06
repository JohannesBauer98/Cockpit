# Vermögen repository guide

Vermögen is a native Swift and SwiftUI application for macOS. Each portfolio lives in a local SQLite database. Portfolio Performance (PP) 0.90.0 XML is an interchange format.

## Workflow

1. Run `git status --short` and preserve existing work in the checkout. Divide independent work by module when using multiple agents. Agree on shared interfaces before changing them.
2. Read the scoped `AGENTS.md`, the [development guide](docs/DEVELOPMENT.md), and the relevant entries in [features](factory/features.json) and [tasks](factory/tasks.json).
3. Before changing financial rules or import behavior, consult the pinned PP source under `work/pp-0.90.0` (commit `789cbb149c2d891d9c353dbac467a15f91e5890b`). Use the installed PP 0.90.0 JAR to obtain independent reference values.
4. Run the relevant checks, build the app, and exercise the affected workflow in the running app. Report the changed areas, checks and results, and outstanding findings. Record only the scope actually verified.

```sh
python3 tools/prepare-example.py
python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
python3 tools/build-native.py
```

## Ownership

- [native](native/AGENTS.md) owns the Swift package, app, CLI and checks.
- [tools](tools/AGENTS.md) owns build, packaging, and reference runners.
- [factory](factory/AGENTS.md) owns feature status, tasks, and evidence validation.
- [docs](docs/AGENTS.md) owns maintained contributor and user guides.
- [reference](reference/AGENTS.md) owns public fixtures and comparison evidence.
- [.github](.github/AGENTS.md) owns hosted checks and tagged releases.

## Data and language

- Write identifiers, source copy, and maintained documentation in English. Put German translations in localization resources. Preserve upstream identifiers, source document text, and persisted values.
- Represent financial values as decimal strings or scaled integers. Preserve PP metadata and references during XML interchange. Surface transformations the destination format cannot represent reliably.
- Keep private XML, databases, and test inputs under `.local/`. Use `work/` for temporary analysis. Never put either in a release archive or commit.
- Run local portfolio checks and UI smoke tests with `.local/fixtures/Vermoegen_Example.xml`. Prepare it with `python3 tools/prepare-example.py` and import it into a separate database under `.local/`. Export to a distinct path.
- Public CI uses `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml`. The executable Swift checks also run with the Command Line Tools. The XCTest target requires full Xcode.
