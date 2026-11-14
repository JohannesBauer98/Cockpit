# Feature instructions

Each PascalCase directory is discovered as an independent Swift target with State and Views. Add a local guide and a smoke suite under tests/macOS/ViewChecks. Never import another Feature target or AppShell. Put reusable report data in AppPresentation, shared SwiftUI charts in AppCharts, Mac-only components in DesignSystem, and domain algorithms in Core. Add the equivalent iPhone flow under CockpitPhoneUI in the same change. New state receives DocumentReading/DocumentEditing with focused test doubles under tests/macOS/ViewChecks. Keep feature behavior out of the compatibility FeatureModel.

Declare each feature's direct dependencies in its required `desktopFeatureDependencies` row in `Package.swift`, including any portable state target. New and migrated features must not import or directly depend on `AppInterface`. See the [desktop dependency rules](../../../../docs/contributing/architecture.md#desktop-feature-dependencies).

Every new or changed view must add/update its deterministic scene in ScreenshotScenes.swift. When capture is requested, capture the affected scenes locally and inspect the real-app PNGs in both languages unless the user narrows the scope.

For the iPhone view, add or update the corresponding PhonePreviewScenes scenario. Follow the root AGENTS.md execution policy for all commands.
