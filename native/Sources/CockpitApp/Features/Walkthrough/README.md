# First-launch walkthrough

The optional six-step tour explains local files, the overview, import review and analysis in about 2½ minutes. It uses native components and a read-only in-memory example; generated design images are not shipped. English source copy and German translations live in AppContracts.

State owns the bounded step sequence and versioned progress values. The shell owns first-install detection, persistence, Help → Replay Tour and file-dialog handoffs. Existing installations are identified by preference or data-directory evidence and keep their launch behavior. In-progress first-run tours resume; skip and finish suppress future automatic offers. Finder documents take precedence. Manual replay preserves the original document and first-run progress.

The shell composes the existing OverviewHistoryPanel and TaxonomyComparison using an immutable adapter derived from reference/synthetic.xml. No database, file catalog, provider, credentials or background timers are created for the example. Import review is an explanatory preview with its apply action disabled.

Run `PP_VIEW_SUITES=view.walkthrough python3 native/UITests/check.py`. The suite also runs in the English localization launch. Scene coverage includes every step in both languages, a minimum-size overview and dark allocation.
