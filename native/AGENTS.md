# Swift package instructions

Keep the dependency direction in [Package.swift](Package.swift). Shared types and calculations belong in PortfolioCore. Import, storage, and provider targets depend on it independently. App and CLI targets compose those modules.

Place new Swift files in the feature or adapter directory that owns the behavior. SwiftPM discovers sources recursively. Update the manifest when adding a target, a resource, or a scoped documentation pair inside a target. Preserve the macOS 14 deployment target and verify with the SDK selected by the repository tools.

Run `python3 tools/check-native.py` for module checks and `python3 native/UITests/check.py` for app logic. Use `python3 tools/build-native.py` for the signed bundle.
