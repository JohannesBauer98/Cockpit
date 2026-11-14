# 0003: Import adapter dispatch

Status: accepted; records the existing dispatch design.

## Context

PDF statement layouts overlap. Provider-specific parsers share some extraction
mechanics, but identical helper names do not establish identical numeric semantics.

## Decision

Keep one PDFAdapters target with provider folders and explicit adapter priorities.
Generate the registry from adapter declarations. ImportKit owns only reviewed
common mechanics and models; financial conversion rules stay in Core or the
provider parser that owns them.

Preserve routing priority, exclusions, input bytes and reference provenance.
Deduplicate helpers only when their bodies and failure behavior agree.

## Consequences

Adding a provider does not require a new SwiftPM target. Routing goldens and
independent PP comparisons cover different questions and remain separate.
Changed oracle tooling never rewrites historical evidence by itself.
