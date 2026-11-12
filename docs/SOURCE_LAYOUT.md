# Source layout

[Package.swift](../Package.swift) lives at the repository root and defines the targets for macOS 14 and iOS 17 or later. Shared code and both platform folders sit beside it. Run development commands from the repository root.

| Location | Responsibility |
| --- | --- |
| [Shared/](../Shared/README.md) | Portfolio rules, storage, import adapters, shared app state, translations and charts. |
| [macOS/](../macOS/CockpitApp/README.md) | Mac launcher, shell, desktop features, design system, resources and [view checks](../macOS/ViewChecks/README.md). |
| [iOS/](../iOS/README.md) | iPhone Xcode project, app resources, [UI features](../iOS/CockpitPhoneUI/README.md), preview host and simulator tests. |
| [Checks/](../Checks/README.md) and [Tests/](../Tests/README.md) | Executable module checks and XCTest coverage for portfolio behavior. |
| [CLI/](../CLI/README.md) and [Support/ReferenceCases/](../Support/ReferenceCases/README.md) | Developer executable and reference check support. |
| [ThirdParty/](../ThirdParty/README.md) | Bundled licensing and attribution. |

For an import, put the parser under Shared, its common preview and destination state under
`Shared/App/FeatureState/Imports`, and the two interfaces under their respective
`Features/Imports` directories. Both apps depend on Shared. Keep app targets independent
of each other and keep Shared independent of both apps. The Mac discovers feature targets
automatically. The iPhone feature folders are part of the single `CockpitPhoneUI` target.

Use the [repository build tools](../tools/README.md) to select the same SDK and caches for the apps and checks.
