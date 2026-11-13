# Working in Persistence checks

- Use isolated temporary SQLite stores and the shared example fixture.
- When changing storage behavior, maintain assertions for reading earlier data and preserving prior state after a rejected mutation. Execute tests only when requested.
