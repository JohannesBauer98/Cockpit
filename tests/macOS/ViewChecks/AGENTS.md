# Application check instructions

Run `python3 tests/macOS/ViewChecks/check.py` only when explicitly requested. Add checks to the closest existing feature file. Use deterministic inputs and isolated SQLite paths. Keep both language launches to cover saved preferences and maintain in-process language change coverage. Requested window, menu, and keyboard verification uses the running app.

Requested visual evidence uses the real-app registry and tools/capture-screenshots.py in English and German unless the user narrows the scope. PR creation does not require app launches or screenshot capture. A changed view must update its scene/map; headless assertions alone do not verify appearance.
