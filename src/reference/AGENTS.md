# Reference guidance

- Preserve upstream fixture bytes, paths, labels, and license notices. Mark synthetic or derived inputs and record their provenance separately.
- Reuse existing independent results. When a new comparison is explicitly requested, record original values with the pinned JAR and oracle tools. Mark missing comparisons as pending. Keep comparison scope, fixture status, and source, input, and tool provenance in the relevant artifact.
- Keep native calculations separate from the independent expected results.
- Keep real portfolio XML, SQLite files, credentials, and private output out of Git. Publish only the intended sanitized results.

## Case manifests

Each `cases/<domain>/<case-id>/case.json` records `id`, owning `module`, registered native `suite`, `inputs`, nullable `oracle` and `comparison`, `status`, `notes`, logical `files`, optional `legacyPaths`, and per-file `sha256`. Include notices, licenses and supporting artifacts in `files`. Use `pending` for incomplete new work and preserve `historical` for moved evidence whose original scope is unchanged.

Create new cases alongside the other cases in the domain and register their suite. Run `python3 tools/generate-reference-catalog.py` after adding a case, and `--check` before verification. Do not edit the generated catalog by hand. Inputs and expected values remain independent; do not replace an oracle merely to make native checks pass.

Keep executable oracle code under `tools/oracle/`. Reuse an existing byte-identical fixture through aliases in its owning manifest instead of adding another copy; preserve every logical scenario and upstream inventory entry. Record changed migration destinations in `tools/cockpit_tools/reference/reference-layout.json`. Any intentional runner revision must pin both its original-source and current-target hashes; never update fixture expectations to hide a difference.
