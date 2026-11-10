# Native Swift package

[Package.swift](Package.swift) defines the Swift targets and their dependencies. The package supports macOS 14 and iOS 17 or later. Shared targets build for both platforms.

- [iOS](iOS/README.md) contains the iPhone-only Xcode target and app resources.
- [Sources](Sources/README.md) contains the app and reusable portfolio modules.
- [CLI](CLI/README.md) contains the developer executable.
- [Checks](Checks/README.md) contains executable module checks.
- [UITests](UITests/README.md) checks app and view-model logic against the production app module.
- [Tests](Tests/README.md) contains XCTest coverage for full Xcode.
- [ThirdParty](ThirdParty/README.md) holds bundled licensing and attribution.

Use the [repository build tools](../tools/README.md) to select the same SDK and caches for the app and checks.
