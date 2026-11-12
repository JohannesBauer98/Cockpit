# Swift package instructions

Use [the folder map](README.md) to choose Shared, macOS, or iOS. Keep the dependency direction in [Package.swift](Package.swift). Shared types and calculations belong in PortfolioCore. Import, storage, and provider targets depend on it independently. App and CLI targets compose those modules.

Place new Swift files in the feature or adapter directory that owns the behavior. SwiftPM discovers sources recursively. Feature directories and scoped AGENTS.md/README.md files are discovered automatically. Update the manifest for other new targets or resources; feature targets must never depend on peers. Preserve macOS 14 and iOS 17 deployment targets. Check shared targets on both platforms; keep AppKit and UIKit at their platform edges. Keep the Xcode application iPhone-only.

During iteration, use `python3 tools/dev.py check --affected` or focused
`check --modules <modules>` / `check --views` commands. At feature completion,
run `python3 tools/dev.py verify` to test and build the apps selected by changed
paths. iPhone-only work uses the simulator and device builds. Shared changes
verify both apps. Use `verify --open` when macOS is affected and you will
exercise the Mac workflow with an isolated synthetic portfolio. Use
`dev.py build` or `dev.py open` to explicitly build or open the Mac debug bundle
without the verification gate. `build-native.py` still defaults to release
for packaging.
