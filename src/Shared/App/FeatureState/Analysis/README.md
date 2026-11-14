# AnalysisState

ReportSettings owns report options and their existing desktop/phone preferences.
OverviewCalculator owns cancellable report requests, freshness and published results.
Callers inject the document snapshot and a current-request predicate; the calculator
does not navigate, open files or retain an application model.

Risk and trade presentation remain shared. Platform UI observation is composed in
AppShell. Both apps retain main's shared default period and preceding-close custom
anchor. The phone's independent home overview and scoped report share the calculator;
the home cache is keyed by document stamp and report options.
