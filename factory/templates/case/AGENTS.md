# Reference work package

Purpose: {{NAME}}. Owner: {{MODULE}}. Suite: {{SUITE}}.

Keep inputs synthetic or public and preserve source bytes. Use the pinned PP 0.90.0 JAR through `tools/oracle/run.py` (or the format-specific runner) to produce an independent oracle. Record the scope and provenance; never infer expected financial results from native output.

Run `PP_CHECK_SUITES={{SUITE}} python3 tools/check-native.py`. Add oracle and comparison artifacts to `case.json`, update their hashes, regenerate the reference catalog, and run its consistency check. Complete when the owning suite passes against the recorded independent result.
