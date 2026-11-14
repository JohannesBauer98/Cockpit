# Contributor recipes

Start with [development](development.md), the [target map](architecture.md#source-layout)
and the closest AGENTS.md. All execution follows the [root policy](../../AGENTS.md#workflow).

## Add a PDF adapter

1. Consult the pin in `tools/oracle/upstream.json`, its retained PP source and
   the matching case under `src/reference/cases/pdf/`.
2. Add the parser and PDFAdapter declaration under `src/Shared/Importers/PDF/`.
   Choose a unique ID and unused priority; preserve existing overlaps.
3. Add focused checks under `tests/Checks/IO/PDF/` and public case metadata.
4. Regenerate the PDF registry and reference catalog only when their inputs change.
5. Maintain shared preview behavior in ImportsState and the Mac/iPhone review flows.
   Record any missing original comparison as pending.

## Add a feature on both platforms

1. Put domain rules in PortfolioCore and shared workflow state under
   `src/Shared/App/FeatureState/`. Reuse DocumentReading/DocumentEditing.
2. Add a Mac feature with Views, state ownership and a concise AGENTS.md under
   `src/macOS/CockpitApp/Features/`. Configure extra dependencies in Package.swift.
3. Add the touch workflow under `src/iOS/CockpitPhoneUI/Features/`.
4. Compose services in each AppShell. Do not grow FeatureModel.
5. Maintain focused state checks, deterministic scenes and the workflow inventory.

## Add a dashboard widget

1. Extend catalog/configuration and report assembly under
   `src/Shared/App/AppPresentation/Dashboards/`.
2. Keep calculations in PortfolioCore and reusable plots in AppCharts.
3. Update both dashboard editors and views. Preserve unknown configuration fields.
4. Add a public reference case where financial behavior changes, plus report checks
   under `tests/macOS/ViewChecks/` and the appropriate iPhone scenario.

## Add a quote provider

1. Implement transport/parsing under `src/Shared/Portfolio/PortfolioMarketData/`.
2. Extend discovery, configuration and shared update behavior under
   `src/Shared/App/FeatureState/MarketData/`.
3. Maintain provider fixtures and checks under `tests/Checks/MarketData/`.
4. Update both source forms, credential handling and localized field labels.
5. Record live-service checks separately from fixture-based parsing checks.

## Handoff

Report changed areas, preserved platform differences, pending comparisons and the
exact checks performed. Tests and builds not requested are reported as not run.
