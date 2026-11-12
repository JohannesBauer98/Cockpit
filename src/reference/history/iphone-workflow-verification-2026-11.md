# Historical Mac and iPhone workflow verification — November 2026

For maintained workflow coverage, see the [Mac and iPhone workflow inventory](../../../docs/contributing/workflow-coverage.md). These records describe only the dated runs and devices noted below.

Review captures on iPhone SE at Accessibility Medium confirmed the full
German benchmark name and the active tab contrast in Dark appearance.
The comparison chart was also exercised with a touch selection on iPhone.

On November 10, 2026, all 40 simulator scenarios were verified on iPhone 17e
with iOS 27.2: 37 passed in the complete run, and the price limit, trade and
weighted group scenarios passed separately after their test gestures were
adjusted. The application code was the same in those runs. The unsigned
iPhone device build and the macOS verification gate passed.

The November 10 follow-up compared actions, report scopes and file flows in the
15 sections. The table below records the workflows and results from that run.
The current iPhone behavior is described above.

| Workflow | Follow-up and evidence |
| --- | --- |
| Global search | Both apps use the same search index. The Mac opened the 12.34 EUR test dividend from search after importing nine entries into an isolated database. On iPhone, a test opens a securities account and a transaction from search and verifies that the hidden amount cannot be used to find the transaction. |
| Journal | Sort and reset filters, export the current view or a selection, and review a multi-row deletion before applying it. An iPhone test saved both exports through Files and deleted only the selected rows. The CSV files were read back: the full view contained nine rows, and the selection contained only the 1.23 EUR fee and the 12.34 EUR dividend. |
| Securities and ledger details | Browse holdings or the security directory, filter by watchlist or status, and apply quote, dividend, watchlist or status actions to selected securities. Security details show positions and offer context-specific transactions. Quote history includes sorting, high, low and volume when present. The simulator exercised holdings, an editor with its security preselected, deactivation, the quote action staying unavailable with an empty selection, independent ledger and journal scopes, and separate latest and historical quotes. |
| Account groups and allocation | Group details show weighted member values, positions and the shared wealth and return chart independently of the main scope. Allocation shows the actual and target figures and their difference at the valuation date. Rebalancing takes the selected taxonomy and requires the entire portfolio scope. Simulator tests exercise the weighted group and journal, verify that the holding's quantity is masked in its accessibility label, and exercise the classification and rebalancing flow. |
| Overview and market data | The overview shows the shared capital gain and offers manual recalculation from report settings. Review quote and ECB rate dates, expected dates, warnings and retrieval times. A simulator test recalculates the overview and verifies the June 30, 2025 quote used in valuation. Another test reviews and corrects the currency of a recognized, unbooked Yahoo index using its stored USD values. That flow uses the same repair rule as Mac and makes a local backup before applying. |
| Portfolios and PDF imports | Close a portfolio, reopen it from recents, locate a missing backup in Files, or remove an entry from recents. Choose the language before opening a portfolio. A simulator test closes and reopens the example, then removes the entry from recents while keeping the portfolio open. The account PDF test removes an invalid second file from the selection before importing the valid statement. |

The follow-up passed the Mac verification gate, an unsigned iPhone device
build, and all 46 iPhone UI scenarios across two simulator batches and focused
reruns on iOS 27.2. The focused runs cover the final changes to overview
recalculation, quote selection and group privacy. The open variants in the
inventory still apply unless covered by the follow-up. Simulator evidence does
not verify physical-device signing, live PP ID, VoiceOver, or every provider
and import format.

Follow-up UI review:

- **Components and patterns — Verified:** Shared search, report rules, chart
  components, formatters and file services were reused. The UI guide now
  records bulk selection, market data dates and correction previews.
- **Languages and values — Verified:** Reviewed changed screen captures in
  English and German, confirmed the localized valuation date, and read the
  exported journal amounts back from both CSV files.
- **Privacy — Verified for selected workflows:** The simulator checks hidden
  amounts in search and hidden quantities in account group accessibility
  labels. The German privacy test also passes. This is not a VoiceOver audit.
- **Content states — Verified for selected workflows:** Checked an empty
  selection, a correction preview, and removing an invalid PDF while keeping
  the valid statement ready to import.
- **Layout and access — Verified for selected workflows:** Exercised search
  and opening a transaction with Return on Mac and the affected tap and Files
  flows on iPhone. Reviewed five German scenes on iPhone SE at Accessibility
  Medium and the overview in Dark appearance. Mac resizing and a complete
  VoiceOver walkthrough remain open.

On November 11, 2026, the iPhone layout refinement covered the overview,
securities directory, journal, performance, allocation, security details,
More, transaction editor, and import review. The Mac verification gate, the
iPhone device build, and 20 targeted iPhone UI scenarios passed across
separate runs. The Mac UI and shared chart rendering stayed unchanged.

- **Components and patterns — Verified:** The iPhone layouts use the shared
  charts, formatters, booking and import services. The UI guide documents
  compact controls, accessible row layout and the fixed task footer.
- **Languages and values — Verified for selected workflows:** Captured the
  nine changed screens in English and German. Read back the two journal
  exports: nine rows in the current view, and only the fee and dividend in
  the selection.
- **Privacy — Verified for selected workflows:** The German privacy scenario
  passed. Captures show masked overview amounts and a chart without amount
  labels. A complete VoiceOver audit remains open.
- **Content states — Verified for selected workflows:** Exercised the empty
  portfolio, booking validation, PDF selection with an invalid file, and CSV
  duplicate protection. Confirmed that sorting the journal by amount removes
  month headings and resetting the sort restores them.
- **Layout and access — Verified on iPhone Simulator:** Reviewed Light and
  Dark appearance. Captured seven German scenes on iPhone SE at Accessibility
  Medium and inspected the journal and import preview at that size. Tested
  touch, keyboard entry, fixed Save and Import actions, and the Files picker.
  Physical-device layout and Mac-specific layout checks were outside this
  iPhone UI change.
