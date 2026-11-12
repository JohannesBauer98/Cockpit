# Source layout

[Package.swift](../Package.swift) lives at the repository root and defines the targets for macOS 14 and iOS 17 or later. Application sources and public reference data live under `src/`; verification code lives under `tests/`. Run development commands from the repository root.

```text
src/
  Shared/       Portfolio modules, import adapters and shared app behavior
  macOS/        Mac launcher, interface, features and resources
  iOS/          iPhone Xcode project, interface, resources and preview host
  CLI/          Developer command-line executable
  reference/    Public fixtures, independent expectations and historical evidence
tests/
  Unit/         SwiftPM XCTest targets
  Checks/       Executable module checks
  macOS/        Mac view and integration checks
  iOS/          iPhone simulator UI tests
  Support/      Reference-case loader shared by verification targets
tools/          Build, verification, generation and oracle commands
docs/           Maintained contributor and product documentation
factory/        Ownership policy and work-package templates
ThirdParty/     Licensing and attribution
```

| Location | Responsibility |
| --- | --- |
| [src/Shared/](../src/Shared/README.md) | Portfolio rules, storage, import adapters, shared app state, translations and charts. |
| [src/macOS/](../src/macOS/CockpitApp/README.md) | Mac launcher, shell, desktop features, design system and resources. |
| [src/iOS/](../src/iOS/README.md) | iPhone Xcode project, app resources, [UI features](../src/iOS/CockpitPhoneUI/README.md) and preview host. |
| [tests/Checks/](../tests/Checks/README.md) and [tests/Unit/](../tests/Unit/README.md) | Executable module checks and XCTest coverage for portfolio behavior. |
| [tests/macOS/ViewChecks/](../tests/macOS/ViewChecks/README.md) and [tests/iOS/CockpitPhoneUITests/](../tests/iOS/CockpitPhoneUITests/) | Mac view/integration checks and iPhone simulator UI tests. |
| [tests/Support/ReferenceCases/](../tests/Support/ReferenceCases/README.md) | Fixture lookup for verification; never linked into the apps. |
| [src/reference/](../src/reference/README.md) | Public verification inputs and historical evidence; outside Swift source targets. |
| [src/CLI/](../src/CLI/README.md) | Developer executable. |
| [ThirdParty/](../ThirdParty/README.md) | Bundled licensing and attribution. |

For an import, put the parser under Shared, its common preview and destination state under
`src/Shared/App/FeatureState/Imports`, and the two interfaces under their respective
`Features/Imports` directories. Both apps depend on Shared. Keep app targets independent
of each other and keep Shared independent of both apps. The Mac discovers feature targets
automatically. The iPhone feature folders are part of the single `CockpitPhoneUI` target.

Use the [repository build tools](../tools/README.md) to select the same SDK and caches for the apps and checks.

Keep target names and dependency boundaries in `Package.swift`. Mac feature directories
remain separate targets; iPhone features remain inside `CockpitPhoneUI`. Localization
stays with `src/Shared/App/AppContracts/Resources`, and platform resources stay with
their app. Local `AGENTS.md` and `README.md` files stay beside the code they describe.

Private inputs and development output belong under `.local/`, upstream source and
experiments under `work/`, and release output under `dist/`. None belongs under `src/`
or `tests/`. Historical reference artifacts retain the paths recorded by their original
runs; they are not instructions for the current layout.
