# Working in Native checks

- Keep checks deterministic. Resolve public fixtures under `reference` and ignored local inputs under `.local` from `CheckPaths.repository`.
- Register new checks in the matching suite and report the number of assertions executed.
- Keep the summary line in sync with the release parser in `tools/native_release.py`.
