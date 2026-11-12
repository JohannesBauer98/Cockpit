# AppShell instructions

Compose the document, reporting, market-data, authentication and file-dialog services here. Only the shell imports all feature targets. Keep AppModel below 200 lines; command implementations and task lifetimes belong to their owning service.

Run `python3 native/macOS/ViewChecks/check.py` and the integrated native checks. Done when document-stamp, persistence, lifecycle, localization and example-portfolio smoke checks pass.

ScreenshotScenes.swift owns deterministic public-fixture process startup. Reuse RootView and fixed scene selections; never load the real portfolio catalog or persist screenshot preferences. Verify changed shell views in both language launches and mapped scenes.
