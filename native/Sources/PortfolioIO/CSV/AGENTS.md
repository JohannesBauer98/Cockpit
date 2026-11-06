# Working in CSV exchange

- Keep headers, separators, date formats, and numeric locale rules compatible with existing files.
- Reuse existing import preview and validation logic for rows that can be represented by the same domain types.
- Use `native/Checks/IO/CSV` for independent cases, including malformed input, duplicate rows, and currency mismatches when relevant.
