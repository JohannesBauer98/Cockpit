# 0002: Linked portfolio storage

Status: accepted; records the existing storage design.

## Context

A portfolio is a local SQLite database that can be linked through a file provider.
Providers distribute files asynchronously and do not provide a database merge protocol.

## Decision

Use DELETE journaling for active files and publish complete SQLite backups through
coordinated atomic replacement. DocumentSession retains a private working copy and
checks the linked fingerprint and unresolved file versions before publishing.
Mutations retain revision history; conflicting writes preserve recovery data.

## Consequences

Do not merge portfolios or copy a live WAL database without its committed sidecars.
A standalone backup and an editable linked file are distinct workflows. Live
cross-device iCloud behavior still requires signed-device evidence; simulator
results do not establish that behavior. See the [storage contract](../contributing/architecture.md#storage-and-numeric-contracts).
