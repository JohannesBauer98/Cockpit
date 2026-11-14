# AnalysisState

ReportSettings owns report options and their existing desktop/phone preferences.
OverviewCalculator owns cancellable report requests, freshness and published results.
Callers inject the document snapshot and a current-request predicate; the calculator
does not navigate, open files or retain an application model.

Risk and trade presentation remain shared. Platform UI observation is composed in
AppShell. Keep custom-period anchors explicit until a separate original comparison
establishes whether the platform policies should converge.
