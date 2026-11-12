# Working in Native checks

- Keep checks deterministic. Resolve public fixtures under `src/reference` and ignored local inputs under `.local` from `CheckPaths.repository`.
- Implement `CheckSuite` beside the owning checks, report the assertion count, and regenerate with `python3 tools/generate-check-registry.py`. Use `PP_CHECK_SUITES` for an exact suite selection.
- Keep the summary line in sync with the release parser in `tools/cockpit_tools/release/evidence.py`.
