# Cockpit application composition

The SwiftUI scene and [AppShell](AppShell/README.md) assemble document, reporting, market-data, authentication and file-dialog services. AppModel contains composition only.

Each [feature](Features) is discovered as its own Swift target. `State` holds
drafts and presentation operations that can run without a window; `Views`
holds the SwiftUI presentation. Use [DesignSystem](DesignSystem/README.md)
for generic controls, [DesktopComponents](../DesktopComponents/README.md)
for domain-aware Mac editors, and the [shared targets](../../Shared/README.md) for
portable behavior. See the [feature instructions](Features/AGENTS.md).

AppContracts contains small shared value/protocol contracts and the localization catalogs. AppInterface preserves the existing screens' observable API while services own its implementation. Do not grow this bridge for new features: use feature-local state and document protocols. The executable [view checks](../../../tests/macOS/ViewChecks/README.md) exercise the same compiled feature targets without opening windows.
