# Cockpit software factory

[Cockpit development](../../.github/workflows/cockpit-mac.yml) handles an issue and
its PR. [Cockpit release](../../.github/workflows/macOS.yml) handles distribution
after a maintainer merges the change and pushes a version tag.

```mermaid
flowchart TD
    Issue["Owner opens an issue, sets status:to-refine or comments /define"] --> Spec["Definition agent writes specification, acceptance criteria and comparison plan"]
    Spec --> Pending["status:needs-approval"]
    Pending --> Approval{"Owner approves the definition with status:ready and selects one route"}
    Pending -->|Owner adds feedback| Issue
    Approval -->|run:local| Local["Implement in a local Codex worktree"]
    Approval -->|run:runner| Mac["Owner posts /run on the issue"]
    Mac --> Runner["Mac runner implements the approved issue"]
    Runner --> Draft["Open or update draft PR"]
    Local --> LocalPR["Open draft PR and request review of its head SHA"]
    Draft --> InReview["status:in-review"]
    LocalPR --> InReview
    InReview --> Checks["Run full macOS and iPhone checks on the candidate"]
    Checks --> Review["Publish before/after evidence, independent review and commit status"]
    Review -->|Changes requested| Approval
    Review -->|Owner approves and merges| Main["main · status:implemented"]
    Main -->|Owner pushes a new version tag| Build["Build DMG and upload both Store builds"]
    Build --> Staged["Stage GitHub draft"]
    Build --> Apple["Submit, then release both approved Store versions"]
    Apple --> Publish["Release workflow publishes the matching GitHub draft"]
    Staged --> Publish
```

## Define and approve the issue

Use the [Cockpit issue form](../../.github/ISSUE_TEMPLATE/cockpit-change.yml).
Opening an issue as the owner starts refinement. For an existing issue,
set `status:to-refine` or comment `/define FEEDBACK`. The hosted agent uses
the [issue skill](../../.agents/skills/cockpit-issue/SKILL.md).

| Issue status | Transition |
| --- | --- |
| `status:to-refine` | Opening an issue as the owner or requesting refinement starts the definition agent and revokes approval. |
| `status:needs-approval` | Posting a proposal puts the issue up for approval. Review the acceptance criteria, comparison and scene IDs. |
| `status:ready` | The owner approves the most recent proposal by applying this label. |
| `status:in-review` | An open Cockpit PR targeting `main` references the approved issue with `Closes #NUMBER`. |
| `status:implemented` | The completing PR merges into `main`. |

During refinement or while approval is pending, new feedback comments from the
owner start another refinement. The agent considers contributor comments, the
previous proposal and the new feedback. After approval, set `status:to-refine`
or use `/define FEEDBACK` to request a scope change. Editing the issue title or
body invalidates earlier proposals. Link follow-up work after merge in a new issue.

After applying `status:ready`, let the workflow finish recording approval and
select exactly one implementation route:

- **`run:runner`**. Comment `/run` to start the approved proposal. You can also use
  the latest proposal's `/run FINGERPRINT` command. The runner implements it with the
  [implementation skill](../../.agents/skills/cockpit-implement-pr/SKILL.md).
  The hosted publisher creates or reuses the issue's draft PR and starts review.
- **`run:local`**. Start a local Codex worktree with the same issue, approved
  definition and implementation skill. Link the issue in the draft PR. Include
  the definition marker described in the skill so review picks up its scenes.

The Actions form on `main` also accepts `define` or `implement` with the issue
number and, for implementation, the approval fingerprint. To revise a factory
draft, update the issue, request a new definition when its scope changes, and
dispatch the approved implementation again.

## Review a candidate

A factory draft starts review automatically. For a local draft or an updated PR,
comment `/cockpit-review FULL_HEAD_SHA` as owner. Alternatively choose `verify` in
Actions with the PR number and reviewed SHA. The dispatch also accepts explicit
space-separated `macos_scenes` and `iphone_scenes`, including `before=after`
mappings. Use an open same-repository PR targeting `main`.

Both platforms run for every review. The macOS job runs tooling tests, the
app build, native and view checks, and SwiftPM XCTest. The iPhone job runs
the full simulator UI suite and an unsigned device build. Each platform
captures the approved scenes at the merge base and PR head with the same
synthetic fixture and language. Images use immutable links on the existing
`cockpit-review-evidence` branch. One runner can process both jobs in sequence.

A fresh hosted Codex session uses the [review skill](../../.agents/skills/cockpit-review/SKILL.md).
Its PR review records the revisions, check outcomes, behavioral comparison,
available screenshot pairs and findings. Failing checks or requested changes
fail the `Cockpit development / review` commit status. Require this status in
the `main` ruleset to enforce it at merge time. After changes, request review
for the new SHA. Approval and merge are manual.

## Test the workflow changes

Run `python3 tools/dev.py check --tooling` from the repository root. The factory
tests use a disposable Git repository and simulated GitHub and model responses
to exercise definition, label approval, draft publication, both platform paths,
stale heads and review evidence. Release tests exercise draft staging with
local artifacts. To exercise the Apple toolchains, use
`python3 tools/dev.py verify --platform both` and
`swift test --scratch-path .local/swift/build` with full Xcode.

After deployment, use a small synthetic issue for the first live run. Check the
agent proposal, approve its fingerprint, then open the draft PR's review for
both platform results and comparison evidence. Use the release workflow's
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
   environment for definition, implementation and independent review. Install
   the existing factory GitHub App on Cockpit with Contents and Pull requests
   write access and Issues read access. Configure its client ID in
   `COCKPIT_FACTORY_APP_CLIENT_ID` and its private key in
   `COCKPIT_FACTORY_APP_PRIVATE_KEY`. The hosted draft publisher uses this
   credential. Grant Workflows write only for approved workflow edits.
5. The manual iPhone build and test commands and the release signing setup
   are in the [Actions runbook](../../.github/WORKFLOWS.md).
