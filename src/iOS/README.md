# Develop Cockpit for iPhone

Open `CockpitPhone.xcodeproj` in Xcode with iOS platform support. Run the
`CockpitPhone` scheme on an iPhone simulator. On a physical iPhone, select a
development team under Signing & Capabilities and run the same scheme. The
project targets iOS 17 or newer and links `CockpitPhoneUI` from the local Swift
package. The Mac remains a separate build.

Run an unsigned simulator build from the repository root:

```sh
python3 tools/build-phone.py
python3 tools/build-phone.py --sdk iphoneos
```

Build output stays in `.local/phone-iphonesimulator` or `.local/phone-iphoneos`. The device build validates compilation and metadata; running it on a physical iPhone requires signing through Xcode.

## Verify an iPhone change

Verification is manual. Run these commands yourself or explicitly request
them from the agent; implementing a change does not start tests or builds.

Use **Open example portfolio** for the public synthetic data. The
[portfolio guide](../../docs/guides/portfolios.md) explains the product workflows.

Run `python3 tools/dev.py verify` from the repository root for the affected
apps. An iPhone-only change runs the simulator tests and device build without
starting the Mac app. For a focused iteration or a full UI regression run:

```sh
python3 tools/test-phone.py --only CockpitPhoneUITests/CockpitPhoneUITests/testMappedCSVImport
python3 tools/test-phone.py
```

Fully qualified target/class/method selections go directly to XCTest. Short method
names and full runs use discovery. Each worker checks the identities and outcomes
in its result bundle against the selected methods. A selection uses one dedicated simulator by default. The full suite distributes
all discovered tests across two. Repeat `--only` to run several methods or pass
`--workers 1` for a serial run. The runner leases its devices across local
worktrees, matches the iOS runtime and device type, and leaves them booted.
Concurrent pooled runs wait for the lease. Before testing, each worker removes
the previous Cockpit app container and resets the test device's Keychain.
The simulator's Files storage persists. Use `--create` for disposable devices
as in factory and standalone CI checks. Use `--simulator UDID` to manage a
dedicated simulator yourself. You can shut down or delete pooled devices in
Xcode between runs. The runner boots or replaces them on demand.

Xcode builds and signs the test products once per run and uses the same
products for every worker. Local iPhone builds and test builds share Xcode's
compilation cache under `~/Library/Caches/Cockpit/iPhone/CompilationCache.noindex`.
DerivedData stays in each worktree. Each run writes the build log, test
identifiers and per-worker XCTest results under `.local/phone-tests`. Compare the
printed build, simulator preparation and test times for repeated runs of the
same selection. See the [screenshot guide](../../docs/contributing/screenshots.md)
for visual evidence.

See [Verification](../../docs/contributing/verification.md) for check scope
and [Mac and iPhone workflow coverage](../../docs/contributing/workflow-coverage.md)
for what has been exercised.
