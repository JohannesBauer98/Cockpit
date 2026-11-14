# 0001: Portable workflows and platform composition

Status: accepted.

## Context

Mac and iPhone share domain rules but originally owned separate asynchronous
download and reporting lifecycles. The Mac FeatureModel is a compatibility API
with optional callbacks; extending it makes unrelated features harder to isolate.

## Decision

Use DocumentReading/DocumentEditing for shared operations. Shared reporting
and market-data services own calculation and request validation; apps own navigation,
dialogs, observation composition and platform-specific policies. Keep policy
differences explicit, including preference persistence and warning presentation.
The current shared report default and preceding-close anchor are inherited from main.

Migrate existing FeatureModel consumers incrementally to narrow contracts or
concrete shared stores. New feature behavior must not add callbacks to the bridge.
Source inspection records and enforces the remaining compatibility surface.

Presentation adapters stay in AppPresentation when they depend on formatting or
localization. Pure workflow state can move into a feature target when doing so
does not introduce a reverse dependency or duplicate a public API.

## Consequences

Both consumers change together for shared behavior. A smaller file is not evidence
of a smaller responsibility: extra protocols and targets require a real consumer
or enforceable boundary. Existing UI workflows and financial algorithms are retained.
