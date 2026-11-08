# Build and verification tooling

- Keep command paths stable for contributors, release packaging, and GitHub Actions.
- Use `native_toolchain.py` for the Swift SDK and caches. Keep transient build products under `.local/`, `work/`, or `dist/`.
- Keep check summaries synchronized across Swift and Python when changing their text. The release parsers require a single successful summary with consistent counts.
- For development/build tooling changes, run `python3 tools/dev.py check --tooling` and exercise the affected command path.
- For changes to release handling, run the release tooling unit tests and exercise the affected build or packaging path. Check the version and signature of the emitted app.
- See [the Oracle guide](oracle/AGENTS.md) for independent Portfolio Performance comparisons.

- Factory policy/screenshot changes require test_software_factory.py, test_capture_screenshots.py and .github/factory/policy.test.cjs. Preserve fail-closed authorization and artifact validation.
- Oracle toolchain configuration lives in oracle/upstream.json. Candidate/Linux runs use PP_UPSTREAM_PIN, PP_PLUGINS, PP_ECJ and JAVA_HOME; never weaken checksum checks or use private inputs for hosted refreshes.
