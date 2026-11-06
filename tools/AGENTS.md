# Build and verification tooling

- Keep command paths stable for contributors, release packaging, and GitHub Actions.
- Use `native_toolchain.py` for the Swift SDK and caches. Keep transient build products under `.local/`, `work/`, or `dist/`.
- Keep check summaries synchronized across Swift and Python when changing their text. The release parsers require a single successful summary with consistent counts.
- For changes to release handling, run the release tooling unit tests and exercise the affected build or packaging path. Check the version and signature of the emitted app.
- See [the Oracle guide](oracle/AGENTS.md) for independent Portfolio Performance comparisons.
