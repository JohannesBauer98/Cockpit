# PortfolioPersistence

Authoritative local SQLite storage for each portfolio.

| Area | Responsibilities |
| --- | --- |
| [SQLite](SQLite) | Opening, schema compatibility, saves, revision checks, undo and redo, and backups |
| [Documents](Documents) | Encoding and decoding persisted document snapshots |
| [Ledger](Ledger) | Validating and applying consistent ledger changes |

`PortfolioStore` owns the SQLite connection and transaction boundaries. `PortfolioSchema` holds the schema version and installation SQL. `LedgerCommands` validates complete document changes before the store commits them.

Schema version 4 stores the current document and up to 30 undo and redo states
as references to compressed blocks. Unchanged blocks are shared across
revisions. Identical saves leave the revision and redo stack alone. Pruning
releases blocks no state needs. The migration reconstructs old undo and redo
states before committing, and can reclaim free pages after the migration.
Explicit backups compact free pages while keeping the complete history.
Older app versions cannot open a database after migration to version 4.
