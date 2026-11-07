# Cockpit for macOS

Cockpit is a native SwiftUI portfolio application. It stores each portfolio in a local SQLite database and imports and exports unencrypted Portfolio Performance XML. It runs on macOS 14 or later.

Download the Apple Silicon test build from [GitHub Releases](https://github.com/JohannesBauer98/Cockpit/releases/latest). The disk image uses ad hoc signing. See the [quickstart](docs/QUICKSTART.md) for installation and portfolio setup.

## Build and check

Run these commands from the repository root with Python 3 and the Apple Command Line Tools or Xcode.

```sh
python3 tools/build-native.py
open dist/Cockpit.app
```

```sh
python3 tools/check-native.py
python3 native/UITests/check.py
python3 -m unittest discover -s tools -p 'test_native_release.py'
```

The checks use the public example portfolio `reference/synthetic.xml`. Set `COCKPIT_EXAMPLE_XML` to check a different PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands. The [development guide](docs/DEVELOPMENT.md) covers isolated databases, targeted checks, and release builds.

## Repository map

| Path | Responsibility |
| --- | --- |
| [native](native/README.md) | Swift package, application, CLI, and executable checks |
| [tools](tools/README.md) | Build, packaging, evidence checks, and PP reference runners |
| [docs](docs/README.md) | Architecture, development, verification, and installation |
| [reference](reference/README.md) | Public fixtures and independent PP comparisons |
| [.github](.github/README.md) | GitHub Actions checks and tagged releases |

See the [verification guide](docs/VERIFICATION.md) for check scope and the pinned PP release comparisons. See [LICENSE](LICENSE) and [NOTICE](NOTICE) for licensing and upstream attribution.
