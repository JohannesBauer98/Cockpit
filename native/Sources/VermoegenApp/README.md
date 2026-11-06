# Vermögen app module

The SwiftUI scene assembles the application, its commands, and window lifecycle. [Session](Session/README.md) owns the active database and reports. [Views](Views/README.md) is organized by feature. `Resources` contains the localization catalogs.

The launcher calls the module's SwiftUI entry point. The executable [view checks](../../UITests/README.md) import this same module in a debug build.
