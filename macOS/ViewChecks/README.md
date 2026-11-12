# Application logic checks

`check.py` runs the debug-only `PortfolioViewChecks` executable against the same SwiftPM app target used by the launcher. The suite checks report presentation, editors, imports, document lifecycle, and both localizations. When the pinned PP source is available, it also compares the dashboard widget identifiers.
