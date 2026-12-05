# Cockpit software factory

Use the factory for features, bugs, and maintenance. Each issue records the
maintainer's implementation route. The PR links the issue and holds the
evidence for the current candidate. The owner approves and merges it.

```mermaid
flowchart TD
    I["1 · Issue · cockpit-issue"] --> T{"2 · Maintainer triage"}
    T -->|run:local| L["3 · Local Codex in a worktree"]
    T -->|run:mac| M["3 · Codex on the dedicated Mac runner"]
    L --> P["Draft PR · cockpit-implement-pr"]
    M --> P
    P --> R["4 · Independent Linux agent · cockpit-review"]
    R --> V["5 · Requested checks and before/after evidence"]
    V --> A{"Owner accepts the result?"}
    A -->|Changes requested| P
    A -->|Merge| N["main"]
    N -->|Owner pushes a new version tag| D["6 · Existing release pipeline"]
```

## 1. Issue and 2. triage

Use [the issue form](../../.github/ISSUE_TEMPLATE/cockpit-change.yml) or
[`$cockpit-issue`](../../.agents/skills/cockpit-issue/SKILL.md) to record
current and expected behavior, scope, acceptance criteria, and the synthetic
scenario or result to compare.

Apply `status:ready` after triage and exactly one of `run:local` and
`run:mac`. Either route supports UI or logic changes. An issue label records
your choice. Start the work explicitly from the issue number. The verification
location can be selected independently for the resulting PR.

## 3. Implement and open a draft

Open a local Codex chat from an isolated worktree and ask
[`$cockpit-implement-pr`](../../.agents/skills/cockpit-implement-pr/SKILL.md)
to implement the issue and open a PR. Continue a local change on its existing
feature branch.

For the remote route, open **Actions → Cockpit Mac factory → Run workflow**
in Cockpit, keep `main` selected, and choose `implement` with the issue
number. The workflow checks the owner identity for the original run and reruns
before queuing work on the Mac. It loads the issue and the selected source commit.
Codex edits a disposable checkout on the Mac. A separate hosted job pushes a
fixed feature branch and opens or reuses its Draft PR. Dispatch the same issue
again to continue an existing draft. Reopen review and refresh evidence after
changes.

## 4. Request an independent review

Comment `/cockpit-review` on the PR as a maintainer. The
[Agentic Workflow](../../.github/workflows/cockpit-review.md) runs on GitHub's
Linux runners with read access to code, issues and PRs. It loads
[`$cockpit-review`](../../.agents/skills/cockpit-review/SKILL.md) from the
PR's base and submits review comments against the current candidate. Request
another review after changing code. The owner reviews the findings and evidence
before approving or merging.

Configure `OPENAI_API_KEY` or `CODEX_API_KEY` in the public Cockpit repo to
enable the Agentic Workflow. Maintain its Markdown source and generated
`cockpit-review.lock.yml` together. See the compiler version and action revision
in the lock header. For the current compiler, pinned to v1.2.2, regenerate with:

```sh
gh aw compile cockpit-review --action-mode action --action-tag 53d0749e19424a918acd82b4d140264ce48f2f14
```

## 5. Verify the candidate

The [manual execution policy](development.md#manual-execution-policy) applies to
both routes. Explicitly request local verification or select `verify` and
provide the PR number, reviewed head commit SHA, and check scope in
**Actions → Cockpit Mac factory** on `main`. Remote verification accepts an
open PR whose source branch is in Cockpit. Review the exact revision before
dispatch. Bring approved work from a fork to a Cockpit branch before running
it on the Mac.

- Select **Affected checks** to run `python3 tools/dev.py check --affected`
  against the PR's merge base. Add the required check results to the PR.
- Enter the requested scene IDs under **macOS screenshot scenes** and/or
  **iPhone screenshot scenes**. Separate IDs with spaces and select a language.
  Use `before-scene=after-scene` when the IDs differ. For a new flow, choose the
  comparable entry point or prior state and describe it in the PR.
- The runner builds the two revisions in distinct source trees with the same
  capture entry points and simulator or window settings. A changed synthetic
  fixture requires a manual comparison with matching inputs. Its PR
  comment records both commits, check outcomes, and the image pairs. Images
  use immutable commit links from the public `cockpit-review-evidence` branch.
  Upload only reviewed public synthetic captures when adding images manually.
- For changes without UI, include the old and new result for the same input and
  the relevant checks. For UI changes, include the
  [UI checklist](ui-guidelines.md#ui-change-checklist). Record interactive or
  device checks separately. Keep the PR in draft while required evidence is
  missing and replace stale evidence when the candidate changes.

## 6. Deploy a release

Merge the accepted PR to `main`. Start deployment by pushing a version tag
as described in [the release runbook](../../.github/WORKFLOWS.md#start-a-release).
Use [`$cockpit-release`](../../.agents/skills/cockpit-release/SKILL.md) for
an explicitly requested release and publication.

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
3. After the safeguards and the runner are in place, set the repository
   Actions variable `COCKPIT_FACTORY_MAC_ENABLED` to `true`. For
   `verify`, only the hosted publishing job receives write permissions via
   the repository workflow token. This mode is ready to pilot before
   configuring the implementation credentials.
4. To enable `implement`, add `COCKPIT_FACTORY_OPENAI_API_KEY` to the
   `cockpit-factory` environment for the Mac job. Install a GitHub App scoped
   to Cockpit with **Contents: read and write** and **Pull requests: read and
   write** for the hosted publisher. Configure
   `COCKPIT_FACTORY_APP_CLIENT_ID` as a variable and
   `COCKPIT_FACTORY_APP_PRIVATE_KEY` as a secret in that environment.
   Grant **Workflows: write** only if the app should also publish changes to
   Actions workflows. Leave the default branch protected, with the app
   subject to the same protection. Configure the repository model secret
   separately if you want to run the Linux PR reviewer.
5. The routing labels are available in [Cockpit's label list](https://github.com/JohannesBauer98/Cockpit/labels).

Start the pilot with a same-repo UI draft and dispatch verification for one
known scene per affected platform. Confirm that the runner can boot the
iPhone simulator and render both revisions and that the image pairs are visible
in the PR. Then dispatch a triaged issue with `run:mac` to exercise the
implementation and publishing jobs.
