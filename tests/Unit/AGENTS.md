# XCTest agent guide

- Use synthetic public data in XCTest cases. Store private test inputs under `.local/`.
- Place new reference assertions in the [executable check suite](../Checks) when they must run with the Command Line Tools.
- Preserve test target paths and dependencies in [Package.swift](../../Package.swift) when organizing the suite.
