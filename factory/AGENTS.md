# Factory guidance

- Preserve stable IDs, dependency edges, status values, and the documented upstream baseline.
- Update evidence paths when source or checks move. Give new evidence a concrete scope and keep it linked to a test that can be rerun.
- Mark a feature verified only for its demonstrated scope. Keep uncovered variants visible and leave `fullParity` false while coverage is incomplete.
- Complete tasks only after their prerequisites and native comparisons pass. Keep private material out of evidence.
- Run the factory validator and unit tests after editing the inventory.
