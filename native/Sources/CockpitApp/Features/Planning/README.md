# Planning

`State` contains drafts and presentation operations that can run without a window. `Views` contains SwiftUI presentation. Shared components live in DesignSystem.

The Mac and iPhone forms build the same `InvestmentPlanFormDraft` in
`AppPresentation`. The draft owns cent precision, fee and tax validation,
the interval representation, and stale plan detection. The planning state
module handles due dates and execution.
