# Working in Import previews and batches

- Keep candidate creation side-effect free. The caller owns confirmation and persistence.
- Preserve source attribution and deterministic matching. Reject ambiguous or inconsistent matches before applying a batch.
- When explicitly requested, check preview, duplicate, and reconciliation behavior with `PP_CHECK_MODULES=io python3 tools/check-native.py`.
