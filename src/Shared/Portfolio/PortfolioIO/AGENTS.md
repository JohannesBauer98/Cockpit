# Working in Portfolio IO

- Keep parsing and preview construction here. Keep database writes in PortfolioPersistence and user confirmation in CockpitApp.
- Use the existing decimal, currency, and date helpers. Retain format keys and provider text in their original language.
- Consult the pinned Portfolio Performance 0.90.0 source and existing independent results for new financial rules. Execute the reference JAR only when requested and report missing comparisons as pending. Keep test evidence next to the matching format in `tests/Checks/IO`.
