# Application check instructions

Run `python3 native/macOS/ViewChecks/check.py`. Add checks to the closest existing feature file. Use deterministic inputs and isolated SQLite paths. Keep both language launches because the interface language is set on startup. Use the running app for window, menu, and keyboard verification.

PR visual evidence uses the real-app registry and tools/capture-screenshots.py. Keep launch in English and German even for non-UI PRs. A changed view must update its scene/map; headless assertions alone do not verify appearance.
