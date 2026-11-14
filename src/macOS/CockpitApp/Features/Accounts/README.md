# Accounts

`State` contains drafts and presentation operations that can run without a window. `Views` contains SwiftUI presentation. Shared components live in DesignSystem.

The Mac and iPhone use `AppPresentation/Accounts/LedgerDetailReport.swift` for balances,
position metrics and the separate reference account, and `LedgerOwnerDraft.swift`
for account and portfolio edits. The detail owns its scope independently of the
global overview; it uses the shared valuation date, period and cost method.
