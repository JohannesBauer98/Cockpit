# Cockpit software factory

[Cockpit issues](../../.github/workflows/cockpit-issues.yml) handles issue
refinement, approval and implementation. For local checks, see the
[verification guide](verification.md).
[Cockpit PR issue status](../../.github/workflows/cockpit-pr-status.yml)
updates linked issues on same-repository PR opens, edits and reopens. Pushes to
main resolve merged PRs and mark their linked issues implemented, including
PRs from forks.

```mermaid
flowchart TD
    Issue["Issue opened"] --> Authorization{"Owner opened or authorizes refinement"}
    Authorization --> Spec["Definition agent writes specification, acceptance criteria and comparison plan"]
    Spec --> Pending["status:needs-approval"]
    Pending --> Approval{"Owner approves the definition with status:ready and selects one route"}
    Pending -->|Owner adds feedback| Spec
    Approval -->|run:local| Local["Implement in a local Codex worktree"]
    Approval -->|run:runner| Runner["Mac runner implements the approved issue"]
    Runner --> Draft["Open or update draft PR"]
    Local --> LocalPR["Open draft PR"]
    Draft --> InReview["status:in-review"]
    LocalPR --> InReview
    InReview -->|Owner approves and merges| Main["main · status:implemented"]
```

## Define and approve the issue

Use the [Cockpit issue form](../../.github/ISSUE_TEMPLATE/cockpit-change.yml).
Opening an ordinary issue automatically starts refinement only when the repository
owner opens it. Issues from other authors wait until the owner applies
`status:to-refine`; issue creation alone does not start the factory.
For a mirror already managed in Multica, the repository owner must open the
issue and start the body at the first character with this exact sentence.

`Tracked in [Cockpit Software Factory · JOHA-2](https://multica.ai/johannes-bauer/issues/JOHA-2).`

Use the same positive JOHA number in both places without leading zeros.
Further text can follow after whitespace, as in [#235](https://github.com/JohannesBauer98/Cockpit/issues/235).
Only automatic refinement on opening is skipped. The link grants no approval.
Explicit owner actions, approval checks and PR synchronization still apply.
Reference the Multica key in the PR and put `Closes #235` on its own line
with the actual mirror number. Multica manages completion after merge.

The hosted agent uses
the [issue skill](../../.agents/skills/cockpit-issue/SKILL.md).
For visible changes, both skill-assisted issue drafts and hosted proposals include a
current native UI reference for each affected platform. Codex reads the relevant
SwiftUI views and selects existing bounded capture scene IDs. A disposable
GitHub-hosted Mac builds the unmodified trusted checkout and captures the first
selected scene from the Mac app or from the iPhone app in an iOS Simulator.
Issue and model content cannot supply source edits to this pre-approval job; the
proposal text describes the intended change while the image documents the current
baseline. Internal changes skip this job. A failed build or capture leaves the
issue in refinement. A separate job embeds the PNGs in the approval comment using
commit-pinned links on `cockpit-review-evidence`. Owner feedback can revise the
scene selection before approval.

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
  The hosted publisher creates or reuses the issue's draft PR.
- **`run:local`**. Start a local Codex worktree with the same issue, approved
  definition and implementation skill. Link the issue in the draft PR. Include
  the definition marker described in the skill to identify the approved comparison plan.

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

After publication, the maintainer reviews the candidate. For independent
review on request, use the [review skill](../../.agents/skills/cockpit-review/SKILL.md).
For requested platform checks, use the [verification guide](verification.md).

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
`run:runner`, then inspect the published draft and the linked issue status.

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
   The implementation job uses the `cockpit-macos-factory` label by default.
   Set `COCKPIT_FACTORY_MACOS_RUNNER` to select a different runner label.
   Start the registered runner while the MacBook is awake and connected. Jobs
   wait for a matching online runner. Mac screenshots need a GUI session.
4. Configure `COCKPIT_FACTORY_OPENAI_API_KEY` in the `cockpit-factory`
   environment for definition and implementation. Install
   the existing factory GitHub App on Cockpit with Contents and Pull requests
   write access and Issues read access. Configure its client ID in
   `COCKPIT_FACTORY_APP_CLIENT_ID` and its private key in
   `COCKPIT_FACTORY_APP_PRIVATE_KEY`. The hosted draft publisher uses this
   credential. Grant Workflows write only for approved workflow edits.
