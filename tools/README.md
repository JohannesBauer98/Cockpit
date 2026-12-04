# Developer commands

Run these commands from the repository root. The scripts at this level are the
stable entry points used in documentation and CI. Put implementation in
[cockpit_tools/](cockpit_tools/) and Python tests in [tests/Tooling/](../tests/Tooling/).

Tests, builds, verification, captures, and oracle runs execute only when you
run a command or explicitly ask the agent to do so. They are not implementation
or completion requirements. See the [manual execution policy](../docs/contributing/development.md#manual-execution-policy).
Requested commands still execute their necessary internal steps: tests may
compile test products, and builds validate registries and application boundaries.

| Implementation | Responsibility |
| --- | --- |
| `development.py` | Local check, verify and isolated launch workflows |
| `toolchain.py` | Shared Swift SDK and cache configuration |
| `macos/` | Mac builds, bundle assembly, icon and screenshots |
| `iphone/` | iPhone builds, simulator UI tests and screenshots |
| `verification/` | Check runners, CI results and affected app selection |
| `release/` | Release verification, packaging and disk images |
| `generation/` | Swift check, view and PDF registry generators |
| `reference/` | Reference-case lookup, catalog and migration tools |

The independent Portfolio Performance runners and upstream pin live in
[oracle/](oracle/README.md). When adding a tool that affects CI, update the
planner and cache inputs for its implementation path.

| Command | Purpose |
| --- | --- |
| `python3 tools/affected-checks.py` | Print the planned scope without running tests or builds |
| `python3 tools/dev.py check --affected` | Run domain checks when affected, all Mac view checks when Mac is affected, and Python tooling tests |
| `python3 tools/dev.py check --modules io,persistence` | Run focused debug module checks |
| `python3 tools/dev.py check --views` | Run all view-check language modes |
| `python3 tools/dev.py check --tooling` | Run all Python tooling tests |
| `python3 tools/dev.py build` | Build or reuse `.local/dev/Cockpit Portfolio.app` in debug |
| `python3 tools/dev.py open` | Build and launch the debug app with fresh isolated data |
| `python3 tools/dev.py verify` | Test and build the apps selected by local changed paths |
| `python3 tools/dev.py smoke` | Build and open an isolated Mac smoke session; press Enter to quit the test app |
| `python3 tools/dev.py verify --open` | Run the same smoke session after verification when macOS is in scope |
| `python3 tools/dev.py verify --platform iphone` | Run the simulator suite and the unsigned iPhone device build explicitly |
| `python3 tools/check-native.py` | Run the Swift check suite; `--configuration release --all-products` builds every optimized product in one SwiftPM run |
| `python3 tools/verify-mac.py` | Build the Mac verification products together, run checks and package the debug app; CI and `dev.py verify` pass the planned domain-check scope |
| `python3 -m unittest discover -s tests/Tooling -p 'test_native_release.py'` | Test release verification tooling |
| `python3 tools/native_icon.py` | Regenerate the tracked app icon after changing its renderer or generator |
| `python3 tools/build-mac.py` | Build and sign the macOS app at `dist/Cockpit Portfolio.app`; Release by default, `--debug` for Debug |
| `python3 tools/build-phone.py [--sdk iphoneos]` | Build the unsigned iPhone app for simulator (default) or device with full Xcode |
| `python3 tools/test-phone.py --create` | Build iPhone test products once and run the full UI suite across two disposable simulators |
| `python3 tools/build-dmg.py` | Build and verify `dist/Cockpit-<version>-macOS-<architecture>.dmg` from the built app's metadata; `--prebuilt` packages the release build from `check-native.py --all-products` |
| `python3 tools/release-native.py` | Verify both Swift configurations, build the app, and record a release checkpoint |
| `python3 tools/package-native.py <new-directory>` | Package a committed checkpoint and its matching app and source |
| `python3 tools/run-native.py PortfolioChecks` | Run the native check executable directly with the project Swift toolchain; prefer `dev.py check` for registry validation |

`cockpit_tools/macos/build.py` defines the default application version and build number. Both build scripts accept `--version MAJOR.MINOR.PATCH` for a version tag. See the [development guide](../docs/contributing/development.md) for local setup and [CI and releases](../.github/WORKFLOWS.md#package-a-local-release-candidate) for packaging.

## Entry point maintenance

`build-mac.py` replaces `build-native.py`; update local commands to the new
name. There is no compatibility wrapper. `dev.py build`, Mac verification,
and release packaging use the renamed entry point.

The unused `native_toolchain.py` cache-fingerprint command has been removed.
SDK and cache configuration remain in `cockpit_tools/toolchain.py`, which
build and test runners import directly. Keep the manual check, release,
screenshot, and oracle tools: they serve distinct workflows. The
`reference_cases.py` import bridge is still used by independent oracle runners,
and the reference migration tools preserve historical relocation evidence.
