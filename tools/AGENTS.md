# Build and verification tooling

- Keep command paths stable unless a rename or removal is requested; update callers, documentation, and planner mappings together.
- Use `cockpit_tools/toolchain.py` for the Swift SDK and caches. Keep transient build products under `.local/`, `work/`, or `dist/`.
- Keep check summaries synchronized across Swift and Python when changing their text. The release parsers require a single successful summary with consistent counts.
- Manual tooling verification: `python3 tools/dev.py check --tooling` and the affected command path. Run these only when explicitly requested; tooling edits do not require executing them.
- For requested release verification, use the release tooling unit tests and the affected build or packaging path, including the emitted app version and signature. Do not start release verification automatically after edits.
- See [the Oracle guide](oracle/AGENTS.md) for independent Portfolio Performance comparisons.
- Oracle toolchain configuration lives in oracle/upstream.json. Candidate/Linux runs use PP_UPSTREAM_PIN, PP_PLUGINS, PP_ECJ and JAVA_HOME; never weaken checksum checks or use private inputs for hosted refreshes.
