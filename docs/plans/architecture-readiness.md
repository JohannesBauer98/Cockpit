# Architecture and agent readiness implementation

This work follows the repository execution policy. Tests, builds, simulator runs,
captures and PP oracle runs are not part of this implementation request.

| Step | Work | Status |
| --- | --- | --- |
| 1 | Isolated worktree, branch and repository hygiene | Implemented |
| 2 | Focused guides, recipes, decision records and workflow inventory | Implemented |
| 3 | Source-only inspection and focused tooling coverage | Implemented; not executed |
| 4 | Shared report and market-data services for both apps | Implemented |
| 5 | Narrow compatibility surface and feature ownership | Implemented: Currencies migrated; remaining bridge bounded |
| 6 | Split large source and test files with stable entry points | Implemented |
| 7 | Reviewed PDF helpers and shared oracle execution | Implemented; no oracle run |
| 8 | Diff review and Git delivery | Source reviewed; delivered through this branch and PR |

## Refinements to the initial analysis

- Preserve shared Xcode workspace metadata; ignore only per-user state.
- Keep the documented legacy environment-variable fallback.
- Keep execution opt-in, including source-only inspection and optional hosted checks.
- Move shared components based on their actual consumers; filenames alone do not
  prove a screen is misplaced.
- Compare PDF helper bodies before consolidating; repeated names alone are insufficient.
- Preserve the reporting behavior of the current main branch during service extraction.

## Delivered boundaries

- AnalysisState owns ReportSettings and OverviewCalculator; MarketDataState owns
  MarketDataCoordinator. Both apps compose these services with explicit policies.
- DesignSystem owns generic controls; DesktopComponents owns reusable domain-aware
  Mac editors. Currencies depends on CurrencyWorkspace and no longer requires
  AppInterface or DesktopComponents.
- FeatureModel retains existing consumers while report callbacks are removed.
  A recorded property baseline rejects growth; further migrations can shrink it.
- AppPresentation is grouped by feature without new dependency cycles. Dashboard
  report families, import UI and PhoneModel workflows have separate source files.
- Seven iPhone scenario files extend the existing XCTestCase. Test identifiers and
  Xcode registration are retained; affected-test selection reads the full directory.
- Seven PDF adapters share the two existing line-normalization modes. Numeric
  parsing, dispatch priorities and public reference artifacts are unchanged.
- Current oracle runners share compiler invocation and runtime provenance.
  Specialized fixtures and explicitly pinned candidates retain their entry points.

## Integration with current main

The branch incorporates main at 0af31b10. Its shared default period, preceding-close
custom anchor, independent iPhone home overview/cache, online security discovery,
asynchronous database opening and new UI components are retained. The 58 current
iPhone test definitions are organized into the seven scenario files. Domain-aware
TransactionInspector and SecurityEditorLayout follow their consumers into
DesktopComponents; generic chart, selection and loading controls stay in DesignSystem.

## Review and execution record

Source and diffs were reviewed. The view registry generator updated tracked source
for the new shared-service suite. No tests, builds, source inspection, simulators,
screenshots or PP oracle executions were run.

Added test definitions cover stale/cancelled requests, failed quote persistence,
idempotent saves, report preferences, PDF line preservation, split scenario
discovery, source inspection routing and oracle pin/provenance contracts. Their
results remain pending until explicitly requested execution.

The retained PP source directory was unavailable in these worktrees. The PDF
change extracts matching existing helper bodies without changing import rules;
no new upstream financial comparison is claimed. Existing reference evidence is
preserved. Full platform runtime compatibility is not established by source review.

## UI checklist

- **Components and patterns — Verified by source review:** Existing view bodies
  and controls are reused under clearer ownership; no visual redesign.
- **Languages and values — Open:** English/German runtime review not run.
- **Privacy — Open:** Runtime masking and accessibility review not run.
- **Content states — Open:** New service test definitions not executed.
- **Layout and access — Open:** Neither app was launched; interaction, appearance,
  Dynamic Type, keyboard and VoiceOver verification remain manual.
