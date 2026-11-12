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
starting the Mac app. Run `python3 tools/test-phone.py --create` to
exercise all discovered UI scenarios on two disposable iPhone simulators.
Xcode builds and signs the test products once so each simulator can use its
own Keychain. The tests use no Apple account and save separate XCTest result
bundles and logs under `.local/phone-tests`. Use `--workers 1` for a serial run
or `--only testMappedCSVImport` for a focused run. See the [screenshot guide](../../docs/contributing/screenshots.md) for visual evidence.
The runner prefers a standard iOS runtime when Xcode also has a runtime
dedicated to a particular device.

See [Verification](../../docs/contributing/verification.md) for check scope
and [Mac and iPhone workflow coverage](../../docs/contributing/workflow-coverage.md)
for what has been exercised.
