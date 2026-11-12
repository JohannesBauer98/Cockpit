# Software factory

The repository contains a bounded issue-to-PR pipeline, deterministic merge/tag
controllers, public-fixture screenshots and a monthly Portfolio Performance
watcher. Activation and the rollout evidence below are separate from installing
these files. Defaults are shadow review, manual merge, release:none and
`tools/oracle/upstream.json` `autoGo: false`.

## Activate after merging the installation PR

1. Install a GitHub App on this repository only. Grant contents, issues and pull
   requests read/write, and Actions, checks and commit statuses read. Do not give
   it a branch-protection bypass. Set secrets `FACTORY_APP_ID` and
   `FACTORY_APP_PRIVATE_KEY`, and variable `FACTORY_APP_LOGIN` to its exact bot
   login, including `[bot]`.
2. Add `OPENAI_API_KEY` (gh-aw also accepts `CODEX_API_KEY`; do not set both unless
   intentionally selecting the latter). Optional `FACTORY_MODEL` overrides the
   source default. The API account must support the selected model.
3. Enable **Allow GitHub Actions to create and approve pull requests**. Reviews
   use GITHUB_TOKEN as `github-actions[bot]`, while the author/branch writes use
   the factory App. If that repository setting is unavailable, keep shadow mode
   until a separate review identity is configured.
4. Run `factory-setup` manually as the owner to reconcile the versioned labels.
5. Protect main: require `native` and `screenshots`, an approving review, stale
   approval dismissal, and branches to be up to date. Require PRs for every push;
   disallow force pushes/deletions and bypasses. Enable squash merge only. The
   native matrix retains its existing checks/order and now has a stable `native`
   aggregation check for this protection rule.
6. Set `FACTORY_ENABLED=true`. Leave `FACTORY_REVIEW_MODE=shadow` and
   `FACTORY_AUTO_MERGE=false` while collecting owner/agent comparison evidence.
   Once those comparisons pass, set review mode to `active`; enable automatic
   merges separately. Upstream and policy/instruction changes still require an
   owner approval of the current head.

No secret values belong in Git, issue bodies, artifacts or agent prompts. The
installation PR does not create an App, supply an API key, dispatch paid agent
runs, change branch protection or claim the rollout trials have happened.

## Issue and PR flow

Use the **Software factory request** issue form. `factory-refine` follows the
ownership/scoped-guide chain, preserves the original request and writes the
refined template. It recommends a release in prose and adds `factory:ready`.
Only the owner can authorize an ordinary implementation with `factory:go`.
Recommendations and dropdown text do not authorize a release tag.

`factory-implement` creates an App-authored PR closing the issue. Linux agents
edit and run available checks; the macOS workflows build and exercise SwiftUI.
Do not report macOS results from a Linux agent. Code-writing outputs exclude
workflow files, private data, work/ and dist/; sensitive-file changes require owner
review before deterministic merging.

`factory-control` waits for successful native and screenshot workflow runs for
the exact live PR head. It applies `factory:checks-passed` with the App token to
trigger `factory-review`. The review reads the diff and downloaded PNGs without
executing PR code. Shadow verdicts are comments; review/label mutations are
staged until active mode. Active review submits an approval or requests changes.

The controller reserves `factory:attempt-1` and then `factory:attempt-2` before
starting the fix agent. Historical label events count reservations: removing a
label cannot reset the budget. A third request sets `needs-human`. Agent failure,
timeout or cancellation also hands off; rerun deliberately after resolving it.
Workflow time, turns and AI credits are bounded in each source. `factory-metrics`
reports PR lead time, needs-human rate and reserved fix rounds in its job summary.

The merge controller rechecks live labels, issue authorization, head-specific
approval by an independent trusted identity, all statuses/checks and both named
workflow results. Its squash request includes the head SHA. GitHub branch rules
remain authoritative. Newly pushed commits invalidate old approvals. Merge
requires exactly one same-repository closing issue and an App-authored branch.

The release controller serializes merged factory PRs and reads their GraphQL
closing issue. Missing/none means no tag. A single patch/minor/major label must
have been applied by the owner; conflicting or agent-applied release labels fail
closed. Versions sort numerically; the first is v0.1.0. Reruns reuse a tag already
pointing at that merge. The App pushes the lightweight tag, which triggers the
existing native tag build and release publishing job. There is no model in
merging, versioning, tagging or publication.

## Screenshots

`ScreenshotScenes.swift` renders the real RootView, navigation targets and
selected fixture security in a fixed light 1360×900 point window. The app reads
only `reference/synthetic.xml`, stores it in a newly created isolated SQLite
file, sets UTC and a fixed valuation/report date, disables animations, fixes the inactive control/window state and exits
after rendering with AppKit's cacheDisplay. Presentation-only dashboard/watchlist
fixture state is created without altering financial inputs. Preferences use a
volatile domain; no background account or quote work starts. Screen Recording
permission is unnecessary.

```sh
python3 tools/build-native.py --debug
python3 tools/capture-screenshots.py --changed-files \
  native/Sources/CockpitApp/Features/Payments/Views/PaymentsPage.swift
```

A PR body can select Mac scenes explicitly:

```html
<!-- factory:screenshots dashboard payments@de security-detail -->
```

No language suffix means both languages; launch always runs in English and
German. Without a block, `.github/factory/scene-map.yml` maps changed paths to
scenes and samples up to 12 for broad changes. An explicit block selects the Mac scenes you want to review. Invalid/unknown head scenes fail. Contributors changing a view must keep
the registry and map current. The head selection is reused on the merge base.
New scenes have no before image; a merge base predating screenshot mode is
explicitly reported as unavailable rather than represented by a fabricated PNG.

`pr-screenshots` builds/captures the head and merge base with read-only
credentials for relevant macOS changes, verifies PNG dimensions, checksums, decoded pixels and a timeout,
then uploads the manifest/images. A deliberately skipped capture uploads only
its context, so factory review can still run. Empty, uniform, corrupted or
crashed scenes fail the `screenshots` check. Scale can differ between machines;
compare captures from the same runner/OS.

The separate default-branch publisher validates the run/head/PR association and
artifact member names, sizes and hashes. It never extracts or executes PR code.
It stores changed image pairs and new scenes on the `factory-screenshots`
branch and embeds their immutable URLs in one managed **UI screenshots** section
in the PR description. A successful run with no visible changes removes the
section. Closing a PR removes its directory from the tip of the image branch.
Fork publication requires owner approval of that exact head; otherwise evidence
stays in the read-only artifact. Re-run screenshots after approval to publish.
Private repository image URLs require repository access. The publisher follows
the version on the default branch, so changes to publication take effect after merge.

The native workflow captures iPhone screens only for relevant diffs. Update
`.github/factory/phone-scene-map.json` when adding or changing an iPhone scene.
The `iphone-screenshots` artifact samples up to 12 scenes and contains German and English simulator images
and a local `index.html` for the build under test. It stays in the read-only
workflow run; the default-branch publisher continues managing only the Mac
before/after section.

## Upstream releases and independent references

`tools/oracle/upstream.json` owns the current version, source commit, explicitly
used JAR checksums, ECJ checksum and automatic-start switch. Runners and release
checkpoint tooling read the pin. Historic reference filenames, provenance and
catalog aliases retain their recorded version. `PP_PLUGINS`, `JAVA_HOME`,
`PP_ECJ` and `PP_UPSTREAM_PIN` permit a separate Linux/candidate toolchain without
weakening baseline checksum checks.

On the first day of each month at 06:00 UTC (or manual dispatch), `upstream-watch`
selects the next stable release after the pin. It avoids duplicate tracking
work, resolves the tag commit and creates an App-authored analysis issue.
Evaluation children do not block a later tracking release after integration.
The analyzer prepares a blobless clone, per-area diffs and release notes. It
classifies every changed area as port/evaluate/not applicable and preserves the
tracking marker. Persisted XML changes need explicit review. Evaluation issues
remain separate; the pin/reference refresh is required even with no port items.

Owner factory:go on an upstream issue runs `upstream-oracle` first. It downloads
the original Linux distribution's platform-independent JARs, records their
classpath hashes, verifies ECJ, and regenerates tracked public reports. Unknown
recipes, missing public inputs, harness failures and partial coverage stop the
pipeline with needs-human and a diff artifact. Every financial/schema difference
is retained; provenance timestamps are excluded from value comparison. Historical
reports must never be copied and relabeled as freshly generated evidence.

Only a successful complete artifact adds factory:oracle-ready and starts normal
implementation. Its context records the issue, target commit and old baseline.
The implementation and review apply the extra upstream guides/checklist. Use
`tools/oracle/apply-refresh.py` to validate complete coverage, rename reports with
git mv, refresh manifest hashes/catalogs and move the pin. Port financial deltas
with upstream explanations. The monthly path defaults to release:none and
requires owner review during rollout.

Run `upstream-oracle` with workflow_dispatch for the pinned baseline dry run.
It must complete and reproduce the reference values before enabling autoGo.
Some historical artifacts predate the current harness schema or lack tracked
reproduction inputs. A failed dry run is an explicit rollout blocker, not proof
of a financial-rule regression or permission to replace evidence. Review the
reported values/recipes and preserve their provenance before proceeding.

## Compile and verify

gh-aw v1.0.1 was used for this implementation. Its documented sandbox needs Linux;
macOS runs only deterministic build/capture jobs. Authentication accepts
OPENAI_API_KEY; roles live under `on.roles`, limits use top-level `max-turns`,
and App credentials belong in safe-outputs, separate from the read-only agent.
These source/schema decisions were checked against the official release source.

```sh
gh extension install github/gh-aw --pin v1.0.1
gh aw compile --no-check-update --action-mode action \
  --action-tag 221ba4f4319de6b8e809d1a15528b3ae6a818aa5
python3 -m unittest discover -s tools -p 'test_software_factory.py'
python3 -m unittest discover -s tools -p 'test_capture_screenshots.py'
node --test .github/factory/policy.test.cjs
python3 tools/affected-checks.py --validate
```

Commit Markdown sources and compiler-produced lock files together; never hand
edit lock files. Review secret/action manifest changes before using compile's
`--approve`. The locks pin actions/container digests and exclude API keys and
write credentials from the agent container. actionlint v1.7.12 does not yet know
the compiler's documented `job.workflow_ref` and `concurrency.queue` fields;
lint ordinary workflows normally and exclude only those two diagnostics for
generated files.

Official references: [gh-aw v1.0.1](https://github.com/github/gh-aw/tree/v1.0.1),
[Linux sandbox requirement](https://github.github.io/gh-aw/reference/faq/),
[Codex engine](https://github.github.io/gh-aw/reference/engines/codex/),
[GitHub concurrency](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency).

## Rollout acceptance evidence

Local compile/tests, native checks, signed build and actual screenshot evidence
belong in the installation PR. They do not establish hosted agent operation.
After activation, record links/results for: macos-26 scene stability; 3–5 real
refinements; a small App-authored implementation passing both gates; several
shadow reviews matching owner judgment; an owner-authorized patch tag and native
published release; a failing PR fixed within two rounds or handed off; the
complete baseline oracle dry run; and the first reviewed upstream release.
Enable each later-stage switch only when its corresponding evidence exists.
