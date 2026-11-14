# Changelog

## Unreleased

- Consolidate shared application services and feature ownership.
- Add source-only inspection, contributor recipes and architecture decisions.
- Standardize new Swift and Python edits through repository formatting settings.

## Earlier development transitions

These entries record repository transitions, not a new release or a new verification run.

- `tools/build-mac.py` replaced `tools/build-native.py`.
- Portfolio operations moved to the apps; the PortfolioCLI executable was removed.
- Toolchain configuration moved into `tools/cockpit_tools/toolchain.py`; the unused
  `native_toolchain.py` fingerprint command was removed.
- Release CI runs on owner-pushed version tags. iPhone verification is manual.
- `VERMOEGEN_EXAMPLE_XML` remains a compatibility fallback for `COCKPIT_EXAMPLE_XML`.
