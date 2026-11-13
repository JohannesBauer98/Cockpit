# Feature instructions

Each PascalCase directory is discovered as an independent Swift target with State and Views. Add a local guide and a smoke suite under tests/macOS/ViewChecks. Never import another Feature target or AppShell. Put reusable report data in AppPresentation, shared SwiftUI charts in AppCharts, Mac-only components in DesignSystem, and domain algorithms in Core. Add the equivalent iPhone flow under CockpitPhoneUI in the same change. Keep the boundary check, feature smoke suite, and integrated checks available for manual verification; do not execute them as part of implementation or PR creation unless requested.

Every new or changed view must add/update its deterministic scene in ScreenshotScenes.swift. When capture is requested, capture the affected scenes locally and inspect the real-app PNGs in both languages unless the user narrows the scope.

For the iPhone view, add or update the corresponding PhonePreviewScenes scenario. Build the iPhone scheme or exercise a simulator workflow only when requested.
