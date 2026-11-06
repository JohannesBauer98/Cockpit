# PortfolioPersistence

Authoritative local SQLite storage for each portfolio.

| Area | Responsibilities |
| --- | --- |
| [SQLite](SQLite/) | Opening, schema compatibility, saves, revision checks, undo and redo, and backups |
| [Documents](Documents/) | Encoding and decoding persisted document snapshots |
| [Ledger](Ledger/) | Validating and applying consistent ledger changes |

`PortfolioStore` owns the SQLite connection and transaction boundaries. `PortfolioSchema` holds the schema version and installation SQL. `LedgerCommands` validates complete document changes before the store commits them.
