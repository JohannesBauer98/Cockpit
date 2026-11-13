# PortfolioPersistence

Authoritative local SQLite storage for each portfolio.

| Area | Responsibilities |
| --- | --- |
| [SQLite](SQLite) | Opening, schema compatibility, saves, revision checks, undo and redo, and backups |
| [Documents](Documents) | Encoding and decoding persisted document snapshots |
| [Ledger](Ledger) | Validating and applying consistent ledger changes |

`PortfolioStore` owns the SQLite connection and transaction boundaries. `PortfolioSchema` holds the schema version and installation SQL. `LedgerCommands` validates complete document changes before the store commits them.

Schema version 5 stores versioned rows instead of full document block lists.
The public `PortfolioStore` interface still reads and accepts `PortfolioDocument`.
Both applications use the same store and migration; PP XML remains an interchange
format, including preservation of the imported source for export.

| Table | Contents |
| --- | --- |
| `row_states` | A monotonically allocated state number and canonical document hash |
| `document_fields` | Individual collection objects and top-level metadata fields; live quote fields are separate from security metadata |
| `quote_series` | Stable owners for security histories and FX currency pairs |
| `quote_days` | Shared original date strings, referenced by a compact integer |
| `quote_values` | Individual observations with date, exact decimal text and original ordering |
| `project`, `history`, `redo_history` | Current state and undo/redo references, names and action timestamps |

Each value has a half-open validity interval `[since, until)`. A new state closes
only changed or removed rows and inserts only new values. Unchanged rows are
shared across all retained states without copying per-state membership lists.
Metadata payloads use lossless compression; the large original XML is independent
of live quotes. Array order, repeated legacy observations, exact decimal strings,
and optional absent versus empty collections survive round trips.

Saving after undo compares against the last physical state, not necessarily the
visible state. Reusing an existing state can discard the physical tip; pruning
rebases its open intervals to the last retained state. All writes, conflict checks,
pruning and history changes are in one SQLite transaction. Identical saves leave
the revision, database bytes and redo stack alone. Automatic quote updates retain
the existing undo behavior; there is no new retention policy in this change.

Migration reads versions 1–4, including compressed snapshots and legacy history
deltas. It reconstructs every current, undo and redo state before removing old
block tables in the same transaction. Corrupt history rolls back the entire
migration. Schema-5 files are intentionally rejected by older application builds.
Read-only backups can still read legacy formats without migration.

History retains up to 30 undo entries. Pruning removes states and row versions no
retained state needs. SQLite reuses freed pages; optional post-migration compaction
and explicit backups can shrink the file without removing history. A relational
time series can initially occupy more space than compressed JSON: the improvement
is bounded incremental storage for small changes, not a guaranteed smaller initial
file. Reads verify the complete canonical document hash before returning it.
They also validate collection identities, metadata positions, duplicate-observation
ordinals and canonical FX owner keys. These internal keys are not part of the
document hash; checking them prevents a malformed key from passing a read and
breaking a later incremental write. The same validation applies to read-only backups.
