# Cockpit software factory

[Cockpit issues](../../.github/workflows/cockpit-issues.yml) handles issue
refinement, approval and implementation. [Cockpit PR review](../../.github/workflows/cockpit-review.yml)
checks a pull request. For standalone simulator or device checks, use
[Cockpit iPhone tests](../../.github/workflows/cockpit-iphone.yml).
[Cockpit PR issue status](../../.github/workflows/cockpit-pr-status.yml)
updates linked issues on same-repository PR opens, edits and reopens. Pushes to
main resolve merged PRs and mark their linked issues implemented, including
PRs from forks. Status updates run independently of platform reviews. [Cockpit release](../../.github/workflows/macOS.yml) handles distribution
after a maintainer merges the change and pushes a version tag.

```mermaid
flowchart TD
    Issue["Issue opened"] --> Spec["Definition agent writes specification, acceptance criteria and comparison plan"]
    Spec --> Pending["status:needs-approval"]
    Pending --> Approval{"Owner approves the definition with status:ready and selects one route"}
    Pending -->|Owner adds feedback| Spec
    Approval -->|run:local| Local["Implement in a local Codex worktree"]
    Approval -->|run:runner| Runner["Mac runner implements the approved issue"]
    Runner --> Draft["Open or update draft PR"]
    Local --> LocalPR["Open draft PR and request review by PR number"]
    Draft --> InReview["status:in-review"]
    LocalPR --> InReview
    InReview --> Checks["Select macOS, iPhone and hosted tooling checks from the PR diff"]
    Checks --> Review["Publish before/after evidence, independent review and commit status"]
    Review -->|"Failed check in a factory draft"| Retry["One correction and recheck in the same draft"]
    Review -->|"Missing result in a factory draft"| Retry
    Review -->|Owner approves and merges| Main["main · status:implemented"]
    Main -->|Owner pushes a new version tag| Build["Build DMG and upload both Store builds"]
    Build --> Staged["Stage GitHub draft"]
    Build --> Apple["Submit, then release both approved Store versions"]
    Apple --> Publish["Release workflow publishes the matching GitHub draft"]
    Staged --> Publish
```

## Define and approve the issue

Use the [Cockpit issue form](../../.github/ISSUE_TEMPLATE/cockpit-change.yml).
Opening an issue automatically starts refinement for any author. The hosted agent uses
the [issue skill](../../.agents/skills/cockpit-issue/SKILL.md).
For visible changes, both skill-assisted issue drafts and hosted proposals include a
design image for each affected platform. Codex reads the relevant SwiftUI views
and proposes temporary Swift edits to the screens and their capture state.
A disposable GitHub-hosted Mac applies the edits and builds each selected app.
It captures the first proposed after scene from the Mac app or from the iPhone
app in an iOS Simulator. Internal changes skip this job. A failed build or
capture leaves the issue in refinement. A separate job embeds the PNGs in
the approval comment using commit-pinned links on
`cockpit-review-evidence`. Owner feedback can revise the images before approval.

| Issue status | Transition |
| --- | --- |
| `status:to-refine` | The workflow sets this label at the start of refinement. The owner can apply it to request a revision and revoke approval. |
| `status:needs-approval` | Posting a proposal puts the issue up for approval. Review the acceptance criteria, comparison and scene IDs. |
| `status:ready` | The owner approves the most recent proposal by applying this label. The runner starts when the runner route is selected. |
| `status:in-review` | An open Cockpit PR targeting `main` references the approved issue with `Closes #NUMBER`. |
| `status:implemented` | The completing PR merges into `main`. |

During refinement or while approval is pending, new feedback comments from the
owner start another refinement. The agent considers contributor comments, the
previous proposal and the new feedback. After approval, set `status:to-refine`
or use `/define FEEDBACK` to request a scope change. Editing the issue title or
body invalidates earlier proposals. Link follow-up work after merge in a new issue.

Select exactly one implementation route and apply `status:ready` once the
latest proposal is approved. The owner can apply the two labels in either order:

- **`run:runner`**. The second label starts the approved implementation. The runner implements it with the
  [implementation skill](../../.agents/skills/cockpit-implement-pr/SKILL.md).
  The hosted publisher creates or reuses the issue's draft PR and starts review.
- **`run:local`**. Start a local Codex worktree with the same issue, approved
  definition and implementation skill. Link the issue in the draft PR. Include
  the definition marker described in the skill so review picks up its scenes.

The **Cockpit issues** Actions form on `main` also accepts `define` or `implement` with the issue
number and, for implementation, an optional approval fingerprint. To revise a
factory draft, request refinement if the scope changes and apply `status:ready`
when the proposal is approved.

## Review a candidate

Both routes open the draft with the issue link, an implementation summary, a
concrete before/after scenario and the verification status at creation. The
factory takes the summary and scenario from the implementation agent. For local
drafts, fill in the [PR template](../../.github/PULL_REQUEST_TEMPLATE.md)
when creating the PR and name the checks still pending.

Publishing a factory draft ends the issue run and starts a separate **Cockpit PR review**
run for the published commit. The PR links to that run when checks start. For a local draft or an updated PR,
open **Actions → Cockpit PR review → Run workflow** on `main` and enter the PR
number, or run `gh workflow run cockpit-review.yml --ref main -f number=123`.
The workflow records the current head of the open Cockpit PR targeting `main`.
If the head changes, start a new review. The optional screenshot inputs accept
space-separated `macos_scenes` and `iphone_scenes`, including `before=after`
mappings. As owner you can also comment `/cockpit-review` on the PR or use
`/cockpit-review FULL_HEAD_SHA` to request a specific current commit.

Review selects suites from the diff between the merge base and the requested
PR head. Moving a file counts both its old and new paths.

| Changed inputs | Checks |
| --- | --- |
| macOS sources, resources, native checks, SwiftPM tests or reference cases | macOS build, native and view checks, then SwiftPM tests |
| iOS sources, Xcode project, resources or UI tests | Affected simulator UI tests, then an unsigned device build |
| Shared sources, package manifest or resources bundled by both apps | Both Apple suites |
| Tools, Python tooling tests or workflow definitions | Python tooling tests on hosted Linux. Platform build and test scripts also select the app they exercise. |
| Documentation or website alone | Hosted review only |

To preview the selection from a PR checkout, run
`python3 tools/affected-checks.py --candidate --base origin/main`. This prints
the suite names. The PR report lists the planned iPhone UI methods.

Add new UI tests to the Xcode test target under `tests/iOS/CockpitPhoneUITests/`.
PR review reads the candidate's Swift sources. Added and edited test methods run
in their own PR. A change to a private test helper selects its callers, including
tests that reach it through other helpers. Target configuration, shared setup,
ambiguous test declarations and unmapped app paths use the full simulator suite.

For app edits, the planner keeps workflow mappings for shared code and system
interactions. New methods participate without a registry entry. The planner
compares their literal UI identifiers, including those in helpers, with controls
in affected features and their existing tests. Edits confined to labeled SwiftUI
properties can narrow the file-level selection to the controls in those properties.
Tests without a recognized identifier join every affected iPhone app review.
The selection estimates impact from source. The standalone iPhone workflow can
run every test discovered by Xcode.

Each selected Apple suite captures the approved scenes at
the merge base and PR head with the same
synthetic fixture and language. Images use immutable links on the existing
`cockpit-review-evidence` branch. One runner can process both jobs in sequence.

A fresh hosted Codex session uses the [review skill](../../.agents/skills/cockpit-review/SKILL.md).
Its PR review records the revisions, check outcomes, behavioral comparison,
available screenshot pairs and findings. Missing check reports appear in the PR
with a link to the Actions run. A failed check on a factory draft passes the
failure details to a separate **Correct draft PR** run. It updates the same draft
and starts a final review of the corrected commit. If results are missing, the factory repeats verification on the same
commit once. Further failures remain visible in the PR for manual follow-up.
Failing checks or requested changes fail the `Cockpit development / review`
commit status. Require this status in
the `main` ruleset to enforce it at merge time. After changes, request another
review by PR number. Approval and merge are manual.

## Test the workflow changes

Run `python3 tools/dev.py check --tooling` from the repository root. The factory
tests use a disposable Git repository and simulated GitHub and model responses
to exercise definition, label approval, draft publication, both platform paths,
stale heads and review evidence. Release tests exercise draft staging with
local artifacts. To exercise the Apple toolchains, use
`python3 tools/dev.py verify --platform both` and
`swift test --scratch-path .local/swift/build` with full Xcode.

After deployment, open a small synthetic issue for the first live run. Wait
for the automatic proposal, approve it with `status:ready` and
`run:runner`, then open the draft PR's review for the affected platform results
and comparison evidence. Use the release workflow's
`inspect-version` operation on an existing tag for a read-only Store check.

## One-time Mac runner setup

Register the runner directly in the public Cockpit repository only after
applying the repository protections below. GitHub allows public forks and
[recommends private repositories for self-hosted runners](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners).
The dispatch gate applies to this workflow. The custom label routes jobs to
the Mac. Review workflow changes and repository write access while the
runner is registered.

1. In **Settings → General → Pull request permissions**, select
   **Collaborators only**. In **Settings → Actions → General**, select
   **Require approval for all external contributors**. Keep the runner
   label exclusive to the factory, review workflow changes on `main`, and
   leave fork jobs off the Mac.
2. In **Settings → Environments**, create `cockpit-factory` and restrict
   deployment branches to `main`. Register a dedicated Apple Silicon Mac
   under **Settings → Actions → Runners**. Add
   `--no-default-labels --labels cockpit-macos-factory` to GitHub's
   registration command so unrelated jobs selecting generic labels do not
   reach this runner. Use an isolated runner account and disposable
   workspaces with Codex, Python 3, Git, full Xcode, and an iPhone Simulator
   runtime. Keep personal credentials, live portfolios, and release signing
   assets off that runner.
3. Set `COCKPIT_FACTORY_MAC_ENABLED=true` in repository Actions variables.
   The existing `cockpit-macos-factory` label handles implementation and both
   platform jobs. For existing runners with different labels, set
   `COCKPIT_FACTORY_MACOS_RUNNER` and optionally `COCKPIT_FACTORY_IOS_RUNNER`
   to their actual labels. The iPhone runner is a Mac with Xcode and a simulator.
   Start the registered runner while the MacBook is awake and connected. Jobs
   wait for a matching online runner. Mac screenshots need a GUI session.
4. Configure `COCKPIT_FACTORY_OPENAI_API_KEY` in the `cockpit-factory`
   environment for definition, implementation and independent review. Factory handoffs use repository dispatches
   from the existing `cockpit-factory-publisher[bot]` installation. The hosted
   review job requests a Contents-write installation token only for a follow-up. Install
   the existing factory GitHub App on Cockpit with Contents and Pull requests
   write access and Issues read access. Configure its client ID in
   `COCKPIT_FACTORY_APP_CLIENT_ID` and its private key in
   `COCKPIT_FACTORY_APP_PRIVATE_KEY`. The hosted draft publisher uses this
   credential. Grant Workflows write only for approved workflow edits.
5. The manual iPhone build and test commands and the release signing setup
   are in the [Actions runbook](../../.github/WORKFLOWS.md).
