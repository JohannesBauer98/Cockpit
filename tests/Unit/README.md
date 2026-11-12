# XCTest suites

[PortfolioCoreTests](PortfolioCoreTests) contains the SwiftPM XCTest target for the domain module. A complete Xcode installation can run it with `swift test` from the repository root. `Package.swift` declares its explicit path under `tests/Unit`.

The Command Line Tools-compatible parity suite lives in [Checks](../Checks). Run it with `python3 tools/check-native.py` from the repository root.
