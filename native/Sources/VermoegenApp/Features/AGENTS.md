# Feature instructions

Each PascalCase directory is discovered as an independent Swift target with State and Views. Use `python3 tools/new.py feature FeatureName` to create the state, view, smoke suite and local guide. Never import another Feature target or AppShell. Put reusable presentation in DesignSystem and domain algorithms in Core. Run `python3 tools/check-app-boundaries.py`, the feature smoke suite, then the integrated checks before merging shared behavior.
