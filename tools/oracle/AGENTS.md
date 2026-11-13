# Independent reference tools

- Execute oracle runners only when explicitly requested. Derive requested reference results from the pinned Portfolio Performance release source and original JARs. Keep the Java harness free of native business logic.
- Preserve raw fixture bytes, external identifiers, and reference schema fields. Record input, engine, harness, and compiler provenance for generated comparisons.
- Use synthetic public fixtures for tracked evidence. Put private inputs and their reports in `.local/`. Redirect experiments to `work/` before replacing any reference.
- Check corresponding reference evidence when altering an oracle runner or adding a comparison. Keep historical result hashes tied to the commit that produced them.
