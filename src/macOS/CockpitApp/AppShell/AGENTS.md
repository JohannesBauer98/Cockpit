# AppShell instructions

Compose the document, reporting, market-data, authentication and file-dialog services here. Only the shell imports all feature targets. Keep AppModel below 200 lines; command implementations and task lifetimes belong to their owning service.

Maintain coverage for document-stamp, persistence, lifecycle, and localization behavior. View checks, integrated native checks, and isolated example-portfolio smoke tests are manual verification options; execute only what the user explicitly requests.

ScreenshotScenes.swift owns deterministic public-fixture process startup. Reuse RootView and fixed scene selections; never load the real portfolio catalog or persist screenshot preferences. When visual verification is requested, cover changed shell views in both language launches and mapped scenes unless the user narrows the scope.
