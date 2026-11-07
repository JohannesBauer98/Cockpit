# AppShell instructions

Compose the document, reporting, market-data, authentication and file-dialog services here. Only the shell imports all feature targets. Keep AppModel below 200 lines; command implementations and task lifetimes belong to their owning service.

Run `python3 native/UITests/check.py` and the integrated native checks. Done when document-stamp, persistence, lifecycle, localization and example-portfolio smoke checks pass.
