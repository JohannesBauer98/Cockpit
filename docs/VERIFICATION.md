# Verification

The baseline is Portfolio Performance 0.90.0 at commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. The independent oracle executes the installed original JAR. The [reference directory](../reference/README.md) contains recorded comparisons and their scope.

## Cockpit rename validation (7 November 2026)

The rename passed 37,760 native assertions: Core 1,340, IO 35,090, Persistence 87,
Market data 1,238 and Authentication 5. Optional private-oracle and local OAuth
listener checks were not enabled. Bringing in the subsequent main UI changes did
not change these backend sources or native checks. The merged app passed 1,738
view/CSV assertions, one fresh-install language check and 21 English localization
checks. Nine release-tooling tests and twelve factory tests passed. Ownership,
application boundaries, localization syntax and the reference catalog were validated.

A signed debug bundle (binary SHA-256 `26ecaffd8ebbe31f8e1e3a5d5f44d4f85c802f9482add42fc0e0af55d39f8a5b`)
visibly launched as Cockpit with the isolated directory `.local/rename-smoke/data`.
The smoke test created a separate SQLite portfolio, imported
the private example XML, displayed the overview and chart, opened the
Cockpit search and exported to `.local/fixtures/Cockpit_Rename_Export.xml`.
The export matched the input byte for byte; the original downloaded example was
also unchanged. The new database dialog and export filename used Cockpit.

Preference and support-directory compatibility checks used isolated preferences
and files. Credential fallback, replacement and deletion, including failure cases,
used injected stores; live Keychain access and sign-in were not exercised.
Historical reference artifacts and their recorded source names remain unchanged.

## Check layers

CI selects checks from `factory/ownership.json` using `tools/affected-checks.py`.
Selected native modules share one macOS build. Audited presentation-only PRs keep
the complete view suite, startup languages, privacy coverage and signed debug app,
while omitting separate native-rule execution. Only explicitly listed prose/images
can omit macOS and iPhone work; Linux tooling tests still run. High-risk or uncertain changes
keep full native verification. Core/adapter changes also run app integration checks.
See [Development](DEVELOPMENT.md#factory-checks-and-ownership) for eligibility,
package inputs and manual full/package modes. Partial runs never establish release
evidence; release parsers still reject filtered summaries. Main retains the full
gate, and version tags also run optimized native assertions without restored caches.

| Layer | Command or evidence | Scope |
| --- | --- | --- |
| Native assertions | `python3 tools/check-native.py` | Domain calculations, input and output, SQLite, market data, and OAuth protocol behavior |
| Headless views | `python3 native/macOS/ViewChecks/check.py` | View data, report construction, and selected app-state workflows with an injected SQLite database |
| Development checks | `python3 tools/dev.py check --affected` | Existing ownership-selected checks and Python tooling tests; no app packaging |
| Feature completion | `python3 tools/dev.py verify` | Uses CI path ownership to run the Mac debug integration gate, iPhone simulator and device verification, or both. Python tooling runs in every scope. |
| Mac visible smoke test | `python3 tools/dev.py verify --open` | Runs an isolated Mac smoke session when macOS is in scope; press Enter after exercising the workflows to quit the test instance |
| iPhone SDK builds | `python3 tools/build-phone.py` and `python3 tools/build-phone.py --sdk iphoneos` | Unsigned simulator and device builds, including the iPhone-only device-family assertion |
| iPhone UI suite | `python3 tools/test-phone.py --create` | Run real interactions against an isolated simulator and the bundled public XML; executed scenarios are listed in the XCTest result |
| iPhone visible smoke test | Run the shared `CockpitPhone` scheme on a dedicated iPhone simulator | Touch flows, layout, and platform integration actually exercised using a separate synthetic database |
| Release tooling | `python3 -m unittest discover -s tools -p 'test_native_release.py'` | Check summary validation, verification inputs, and PDF corpus counts |
| Release candidate | `python3 tools/release-native.py` | The native assertions in debug and release, headless views, release tooling tests, an app build, and code signature |
| Original comparison | `tools/oracle/` and `reference/` | The exact inputs, fields, and behaviors recorded per case |

The checks use `reference/synthetic.xml` locally and in CI. Set `COCKPIT_EXAMPLE_XML` to check another PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands. The IO and persistence checks validate round-trip and reopen behavior. Use `PP_CHECK_MODULES` for a subset. The output includes the count for each module and shows zero for unselected modules.

Use exact decimal or scaled-integer comparisons for money, shares, and quotes. Use the tolerances documented in each check for IRR, TWR, and other derived values. For a new finance rule, generate the expected result independently with the original PP behavior before comparing native output.

## Reproduce original comparisons

The oracle expects the pinned upstream source at `work/pp-0.90.0`, the installed PP 0.90.0 application, and a pinned ECJ compiler for the Java harness. See the [oracle tools](../tools/oracle/) and the reference files for the input, JAR, compiler, harness hashes, and recorded execution time.

```sh
python3 tools/oracle/run.py reference/synthetic.xml 2025-06-30 2024-12-31
python3 tools/oracle/run-pdf.py comdirect reference/cases/pdf/comdirect/comdirect-Dividende11.txt
python3 tools/oracle/run-quotes.py --provider PROVIDER_LATEST reference/cases/market/latest-provider-fixtures/latest-provider-fixtures.json
```

For the large PDF comparison, run `python3 tools/oracle/regenerate-corpus.py` after setting up the oracle. Then run `PP_CHECK_MODULES=io PP_PDF_CORPUS=1 python3 tools/check-native.py`. It compares the selected corpus against the original values cached under `.local/oracle/` and protects each previously accepted file against regression. Financial bookings and explicit skips count separately. See [Import coverage and boundaries](IMPORT_GAPS.md) for the corpus scope.

Keep private portfolios, provider credentials, raw logs with private data, and generated SQLite files outside Git. Store local material under `.local`, temporary analysis under `work/experiments/<topic>/`, and run output under `work/runs/<date>-<topic>/`. See [workspace storage](DEVELOPMENT.md#workspace-storage) for retention and cleanup.

## Compare a new Portfolio Performance release

Keep the pinned source and JAR. Place the source checkout or verified archive for the candidate release under `work/`, and its installed plug-ins in a separate location. Record the full release commit and SHA-256 of its core JAR. Use the candidate's Java runtime via `JAVA_HOME` if its installation layout differs. Use `--baseline-plugins` if the pinned app is installed outside `/Applications`.

```sh
python3 tools/oracle/regenerate-corpus.py
python3 tools/oracle/compare-import-release.py \
  --candidate-source "$pp_candidate_source" \
  --candidate-version "$pp_candidate_version" \
  --candidate-commit "$pp_candidate_commit" \
  --candidate-plugins "$pp_candidate_plugins" \
  --candidate-jar-sha256 "$pp_candidate_sha256"
```

The command writes `.local/oracle/import-release-delta.json`. It reruns the candidate PDF extractors on the exact pinned corpus bytes and records changed transactions, skips and errors. The full run also compares the pinned and candidate JARs on four transaction CSV exchange-rate matrices, including the purchase pairs used by holdings imports, and selected IB Flex fixtures. The report inventories new, removed and changed upstream PDF and Flex fixtures, registry entries, and PDF, CSV, Flex and XML import source files. New fixture bytes and new adapters require separate qualification. Use `--bank` to run only the selected PDF banks while working on one parser. A failed extractor run makes the command fail and remains visible in the report.

The comparison does not modify the baseline or enable an importer. Review each changed booking against the printed document, add independent reference data and native checks for accepted variants, and keep changes to the baseline explicit. For CSV, Flex and XML behavior outside the report, run the matching oracle before accepting changes.

## Read the recorded evidence

[The native checkpoint](../reference/cases/evidence/checkpoint/native-checkpoint.json) records the inputs, counts, source and binary hashes, and signature result for a particular release run. Each linked comparison preserves its own execution date, source, and scope. Live-provider and visible checks retained from earlier builds are historical evidence.

- The XML checks cover reference graphs, unknown metadata, comments, typed attributes, chart profiles, quote details, and legacy hydration. The [compressed database round trip](../reference/cases/xml/compressed-roundtrip/native-compressed-roundtrip.comparison.json) compared seven report sections with the original JAR.
- The [PDF comparison](../reference/cases/evidence/pdf-corpus/native-pdf-corpus.comparison.json) records each accepted, skipped, or protected statement. CSV comparisons exercise the original extractor stage and selected native preview and commit paths. The original CSV file dialog and tokenizer are outside that coverage.
- The provider comparisons distinguish parser fixtures and simulated HTTP transport from authenticated live requests. Local OAuth tests exercise loopback, state, refresh, cancellation, and races. Browser login and the interactive Keychain flow require a separate check.
- GUI evidence should identify the tested build, input, and steps. A screenshot or headless view check covers only the layout or behavior it actually exercises. Record the exact interactions separately from the release check counts.

The import-coverage work on 7 November 2026 exercised S Broker sale/refund account routing and accumulation tax with a separate database imported from the local example portfolio. Each import was committed and undone. A later ad hoc signed debug binary with SHA-256 `42e92242a34c4c4a7fa78e75c28c0948e1b7c78406ee58f205e73b54a0761d7c` exercised a separate database from `reference/synthetic.xml`. That run previewed and committed the Flatex EUR 4.69 advance tax and EUR 10.70 Bitcoin purchase pair, then undid each import. PDF files for this run were generated locally from the public text fixtures. The holdings FX preview displayed two shares, EUR 99 cash, USD 110 gross, `1 USD = 0.9 EUR`, and a USD 55 historical quote. The earlier holdings run committed and undid the same synthetic purchase. A subsequent signed debug binary with SHA-256 `9f7b06a85d09bbff67d453c79572ddb440d331186ef6b3bb32c96dac21283945` displayed and committed the Flatex EUR 31.21 distribution and EUR 99.39 tax debit together in another copy of the synthetic database. Its preview disclosed the EUR 68.18 net debit, and undo removed the two-booking import. These visible checks cover those selected inputs and interactions.

Git history preserves the old per-iteration reports and test handouts. Add current evidence to the relevant reference files so that future implementations can find the decision and its limits together.

The nominal-purchase and Saxo commission-credit changes were checked with 29,726 IO assertions, including the public PDF corpus and local example XML round trip. The signed debug binary with SHA-256 `6930eb2b169e07605ada12bf7b76e066d7672485239de714dd4df43bcf4b0013` used a separate database imported from a local copy of `reference/synthetic.xml` with an added CHF test account. Its Flatex preview showed 20 shares for USD 2,000 nominal, an EUR 1,173.43 purchase and EUR 0.87 refund, with EUR/USD gross and rate details. Its Saxo preview showed the CHF 1,127.17 sale pair and a CHF 3.00 fee refund, with an import note explaining the credit. Both imports were committed and undone. The PDFs were generated locally from the public text fixtures.

A further run passed 29,761 IO assertions. The signed debug binary with SHA-256 `6f27f8bd3f4c8790587f76fb98596b270f4ccf32c5bead1d06cafb6a97d0602d` imported the three public corporate-income and closing statements together in the synthetic database described above. The preview showed six transaction rows, including the four linked stock-dividend rows, the EUR 0.37 fee and EUR 8.21 interest charge. The account balance became EUR 260.00, matching the combined EUR 46.12 debit from its EUR 306.12 opening balance. Undo restored EUR 306.12 and the prior securities value.

After merging the data-freshness changes from main, the signed debug binary with SHA-256 `5d3e8d5af5253d7cc9244d80922aed32e36d1f2a547726d8f0e9b7b04c8005ca` exercised `FlatExDegiroVerkauf02.txt` through a locally generated PDF in the same synthetic database. The preview retained EUR 0.03 tax on an EUR 3.48 sale and showed the separate EUR 5.90 fee and EUR 2.42 net debit. Saving the three rows changed the account balance from EUR 306.12 to EUR 303.70. Undo restored EUR 306.12. The corresponding IO run passed 29,771 assertions.

The merged source passed 32,443 native assertions (Core 1,340, IO 29,771, Persistence 87, Market data 1,238 and Authentication 7), including the optional PDF corpus and local OAuth checks, plus one fresh-install localization check, 1,660 native view and CSV checks, and 21 localization checks. The current signed bundle was built and its strict code signature verified.

The signed debug binary with SHA-256 `817cb06bd94bb9e5ad3b8b283137721240c0389b46f16f2efc943bb14853ec6d` exercised a mixed batch containing `FlatExDegiroVorabpauschale01.txt` and `FlatExVorabpauschale01.txt`, using locally generated PDFs in the same synthetic database. The zero-tax file showed no transactions and explained that no booking or security was needed. Saving imported only the EUR 4.69 tax debit and changed the account balance from EUR 306.12 to EUR 301.43; undo restored EUR 306.12. The same build imported `biwAGKontoauszug02.txt` as a single EUR 1,300.00 deposit, displayed the separate-securities-document note, and changed the balance to EUR 1,606.12. Undo restored EUR 306.12. This measures parser and PDFKit behavior on generated public fixture PDFs.

The zero-tax and biw changes passed the complete 32,464-assertion native suite (Core 1,340, IO 29,792, Persistence 87, Market data 1,238 and Authentication 7) with the PDF corpus and local OAuth checks. Headless checks passed one fresh-install localization check, 1,660 view and CSV assertions and 21 localization checks. All five release-tooling tests passed. The corpus has 2,215 financial matches, 20 explicit skips, four source-qualified corrections and 296 protected inputs, with no mismatches or accepted-case regressions.

The signed debug binary with SHA-256 `4995df0c27576951ce878cf8a96aad7f5eaae54cbe53245282b39f6b83805574` exercised `AccountStatement11_late24.txt` through a locally generated PDF. Its separate synthetic database was imported from the local synthetic XML described above, with an added USD cash account and a USD 375.93 opening deposit. The preview showed twelve ledger rows: two purchase pairs and eight paid dividends. The added April 8 purchase showed one share, USD 108.42 cash, USD 1.00 platform fee and USD 0.99 commission, with a note explaining PP 0.90.0's omission. Saving all rows produced the statement's USD 208.45 closing balance; undo restored USD 375.93 and the prior securities value. Consolidated EUR totals were unavailable because no valuation exchange rates were supplied. The first Tiger IO run passed 29,841 assertions.

After strengthening the purchase identity checks, the final Tiger IO run passed 29,845 assertions, including 119 Tiger checks and the complete PDF corpus. Headless checks passed one fresh-install localization check, 1,660 native view and CSV checks and 21 localization checks. The rebuilt signed binary with SHA-256 `242cff3ee2e1b35994b354e55041dd24ad40fae07308ac93cb23c81a29c21dbd` was strictly signature-verified and its Tiger preview again showed both purchases and all twelve ledger rows. This last preview was left uncommitted. The current corpus records 2,215 matches, 20 skips, five source-qualified corrections and 295 protected inputs, with zero mismatches or regressions.

The Deka contract changes passed 32,854 native assertions (Core 1,340, IO 30,182, Persistence 87, Market data 1,238 and Authentication 7), including the full PDF corpus and local OAuth checks. After the final page-count allocation bound, all 827 focused Deka checks passed, including an oversized declared page count. Headless app checks passed one fresh-install locale check, 1,660 view and CSV assertions and 21 localization checks. All five release-tooling tests passed. The corpus records 2,215 financial matches, 20 skips, eight independent corrections and 292 protected inputs, with zero mismatches or regressions.

A separate headless PDFKit and SQLite check used generated PDFs of Deka reports 19 and 20, a copy of the public synthetic XML and eight added opening fund positions taken from report 19. The two files produced 84 ledger rows and three new securities. Their combined cash movement, independently calculated from the original JAR rows, was EUR 8,804.14. The account balance became EUR 9,110.26 from EUR 306.12. SQLite retained exact transaction and security values, PP XML export/import retained all rows, and undo restored all original transactions and securities. A derived PDFKit text fixture records the summary reflow found by this check and is compared against unchanged financial sections. The final debug app binary has SHA-256 `edc6c6b86193c53de1a59bc1eab090399b3d00183db35b063096ac9b30b908b5`; its strict code signature was verified. The visible Deka check was subsequently completed in that binary after the desktop was unlocked. Selecting the Q3 PDF before Q2 still produced all 84 rows. The preview displayed the two reference-departure notes and the May 22 dividend showed 12.354 shares. Saving produced EUR 9,110.26 cash; undo restored EUR 306.12 cash and the prior EUR 21,649.69 securities value.
The final PostFinance change passed 30,301 IO assertions, including the local example XML round trip and the complete PDF corpus. A separate run passed Core 1,340, Persistence 87 and Market data 1,238 assertions; the local OAuth run passed all seven Authentication assertions. Together these module runs cover 32,973 native assertions on the final implementation. The focused PostFinance suite passed 359 assertions using a fresh original-JAR result for the mixed statement. Headless app checks passed one fresh-install locale check, 1,660 view/CSV assertions and 21 localization checks; all five release-tooling tests passed. The current corpus records 2,216 financial matches, 20 explicit skips, eight source-qualified corrections and 291 protected inputs, with zero mismatches or accepted-case regressions. Of the protected inputs, PP produces financial output on 128, failed items on 160, skips only on two and a parser error on one.

A separate generated PostFinance PDF exercised PDFKit extraction, exact SQLite financial persistence, PP XML export/import and full undo. It imported 27 cash bookings and no new securities, with an explicit note for three securities cash movements totaling CHF -100.37 that require separate securities statements. Blank original fee notes are represented as absent notes so XML interchange remains lossless. In the final signed debug binary (SHA-256 `0ff6b25c69d099ea676e7d0d0e41bf3d4098a13b1c8f299a75ba16f0d284c83a`, strict signature verified), the visible preview showed all 27 bookings and that note. Saving changed the isolated CHF account from 7,999.42 to 5,881.04; undo restored 7,999.42. The existing EUR account stayed at 306.12. The printed bank closing balance is 5,780.67 after the additional securities cash movements, so it is not the cash-only import result. These generated PDFs establish their measured extraction/parser scope; original bank PDFs were unavailable.

Historical comparisons can cite `.local/evidence/historical/work/` for logs moved out of the scratch directory. These are the original bytes from the recorded run, not newly generated evidence. Their hashes and execution dates remain unchanged; the files stay local and are not included in source archives.
