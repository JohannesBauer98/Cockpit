# Vermögen application composition

The SwiftUI scene and [AppShell](AppShell/README.md) assemble document, reporting, market-data, authentication and file-dialog services. AppModel contains composition only. Features own their State and Views in independently discovered Swift targets. [DesignSystem](DesignSystem/README.md) supplies reusable components and editors.

AppContracts contains small shared value/protocol contracts and the localization catalogs. AppInterface preserves the existing screens' observable API while services own its implementation. Do not grow this bridge for new features: use feature-local state and document protocols. The executable [view checks](../../UITests/README.md) exercise the same compiled feature targets without opening windows.
