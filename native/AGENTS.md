# Swift package instructions

Keep the dependency direction in [Package.swift](Package.swift). Shared types and calculations belong in PortfolioCore. Import, storage, and provider targets depend on it independently. App and CLI targets compose those modules.

Place new Swift files in the feature or adapter directory that owns the behavior. SwiftPM discovers sources recursively. Feature directories and scoped AGENTS.md/README.md files are discovered automatically. Update the manifest for other new targets or resources; feature targets must never depend on peers. Preserve the macOS 14 deployment target and verify with the SDK selected by the repository tools.

During iteration, use `python3 tools/dev.py check --affected` or focused `check --modules <modules>` / `check --views` commands. Use `python3 tools/dev.py build` for the signed debug bundle and `python3 tools/dev.py open` for an isolated launch. Run `python3 tools/dev.py verify --open` at feature completion. The original check/build entry points remain available; `build-native.py` still defaults to release for packaging.
