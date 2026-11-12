# {{NAME}} adapter work package

Module: {{MODULE}}. Suite: {{SUITE}}. Depend only on ImportKit and PortfolioCore. Replace the disabled matcher with an explicit sender/layout predicate. Choose a unique unused priority before the fallback and add public/synthetic fixtures under `src/reference/cases/pdf/`. Establish expected values with the pinned PP 0.90.0 JAR before implementing financial rules.

Add the matching CheckSuite beside the provider's checks, regenerate both registries, and run `PP_CHECK_SUITES={{SUITE}} python3 tools/check-native.py`. Finish with IO and dispatch golden checks. Templates intentionally reject all input until implemented.
