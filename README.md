# Vermögen for macOS

Vermögen is a native SwiftUI portfolio application. It stores each portfolio in a local SQLite database and imports and exports unencrypted Portfolio Performance XML. It runs on macOS 14 or later.

Download the Apple Silicon test build from [GitHub Releases](https://github.com/JohannesBauer98/Cockpit/releases/latest). The disk image uses ad hoc signing. See the [quickstart](docs/QUICKSTART.md) for installation and portfolio setup.

## Build and check

Run these commands from the repository root with Python 3 and the Apple Command Line Tools or Xcode.

```sh
python3 tools/build-native.py
open dist/Vermoegen.app
```

```sh
python3 tools/prepare-example.py
python3 tools/check-native.py
python3 native/UITests/check.py
python3 tools/factory.py check
```

For public checks, set `VERMOEGEN_EXAMPLE_XML=reference/synthetic.xml` instead of preparing a local example. The [development guide](docs/DEVELOPMENT.md) covers isolated databases, targeted checks, and release builds.

## Repository map

| Path | Responsibility |
| --- | --- |
| [native](native/README.md) | Swift package, application, CLI, and executable checks |
| [tools](tools/README.md) | Build, packaging, evidence checks, and PP reference runners |
| [docs](docs/README.md) | Architecture, development, verification, and installation |
| [factory](factory/README.md) | Feature status and evidence requirements |
| [reference](reference/README.md) | Public fixtures and independent PP comparisons |
| [.github](.github/README.md) | GitHub Actions checks and tagged releases |

Feature coverage and outstanding PP 0.90.0 comparisons are tracked in the [feature register](factory/features.json). See [LICENSE](LICENSE) and [NOTICE](NOTICE) for licensing and upstream attribution.
