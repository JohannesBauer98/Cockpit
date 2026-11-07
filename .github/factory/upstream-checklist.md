# Upstream review

- Every port item is implemented or explained; evaluate items have linked issues.
- Artifact identity matches the issue, source commit, public inputs and old pin.
- The refresh is complete. Every changed reference value is explained by a ported
  upstream change or an explicit, reviewed Cockpit divergence.
- References carry the new toolchain provenance; case manifests/hashes/catalogs
  resolve both old aliases and current filenames. Historical evidence stays historical.
- JAR and compiler checksums are validated. No private inputs or work/ are tracked.
- No Eclipse UI code was ported; native boundaries and English/German rules hold.
- XML format/version changes are called out and public fixtures still round-trip.
- Require an owner review for upstream merges during rollout, independently of
  the agent verdict. Keep autoGo false until a complete baseline dry run and a
  reviewed real release establish the phase-six acceptance criteria.
