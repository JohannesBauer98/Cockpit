# Application views

- **Shell** owns navigation, search, portfolio selection, and undo shortcuts.
- **Shared** holds design primitives, privacy controls, and reusable editing helpers.
- **Accounts, Bookings, Currencies, Imports, Planning, Securities, Settings** own the corresponding workflows.
- **Allocation, Analysis, Dashboards, Payments** own report and chart presentation.

A feature directory can contain both views and the presentation types they use. App-wide session state lives in [Session](../Session/README.md).
