# iPhone application instructions

Keep the Xcode target an entry point, signing configuration and app resources. Put app behavior in Swift package targets. Keep the iPhone device family and iOS deployment version aligned with the package. When explicitly requested, build the shared CockpitPhone scheme on iOS or capture screenshot scenarios with a dedicated simulator and synthetic data. Do not start builds or simulators automatically during implementation or at completion. Do not commit signing credentials, captured images, DerivedData or local portfolios.
