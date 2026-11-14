# DesktopComponents

Reusable Mac portfolio editors and file panels, including adapters for legacy
screens that use AppInterface. DesignSystem supplies generic UI primitives.

`DesktopPortfolioControls` is a separate target in [PortfolioControls](PortfolioControls).
It contains domain-aware views with explicit inputs for reports, quotes, planning
and transaction presentation. Migrated features import that target directly.
DesktopComponents re-exports it for legacy callers and supplies their convenience
initializers locally. Shared workflow behavior belongs below both targets.
