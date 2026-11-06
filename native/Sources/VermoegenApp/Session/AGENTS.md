# Session instructions

Keep document changes atomic and routed through the existing store commands. Before applying work produced asynchronously, validate the active document identity and revision. Cancel document-scoped work when switching portfolios. Materialized report data is temporary and must not be written back to the portfolio.
