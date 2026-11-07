# Developer commands

Run these commands from the repository root.

| Command | Purpose |
| --- | --- |
| `python3 tools/prepare-example.py` | Stage the local example XML without replacing a different existing file |
| `python3 tools/check-native.py` | Run the Swift check suite |
| `python3 -m unittest discover -s tools -p 'test_native_release.py'` | Test release verification tooling |
| `python3 tools/native_icon.py` | Regenerate the tracked app icon after changing its renderer or generator |
| `python3 tools/build-native.py` | Build and sign `dist/Vermoegen.app` |
| `python3 tools/build-dmg.py dist/Vermoegen-macOS-arm64.dmg` | Build and verify a new disk image on an Apple Silicon Mac |
| `python3 tools/release-native.py` | Verify both Swift configurations, build the app, and record a release checkpoint |
| `python3 tools/package-native.py <new-directory>` | Package a committed checkpoint and its matching app and source |
| `python3 tools/run-native.py PortfolioCLI <command>` | Run a developer command with the project Swift toolchain |

`build-native.py` defines the default application version and build number. Both build scripts accept `--version MAJOR.MINOR.PATCH` for a version tag. See the [development guide](../docs/DEVELOPMENT.md) for local inputs and release workflows.
