# Working in Persistence checks

- Use isolated temporary SQLite stores and the shared example fixture.
- When changing storage behavior, check reads of earlier data and verify that a rejected mutation preserves prior state.
