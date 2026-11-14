# AppInterface instructions

Keep this macOS compatibility interface independent of feature implementations. Use package visibility. Preserve persisted identifiers and localization keys. The integrated native view checks are available for explicitly requested verification; do not run them automatically after changes.

Keep the `FeatureModel` declaration surface frozen except for removals. Do not add `FeatureModel` extensions in app sources. Remove retired signatures from the [compatibility snapshot](../../../tools/cockpit_tools/verification/compatibility-surface.json) in the same change as their declarations. Use focused document contracts and shared services for new or migrated consumers.
