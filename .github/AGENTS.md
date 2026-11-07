# GitHub workflows

- Preserve the check order and synthetic fixture configuration. Keep workflows independent of local portfolio data and external account credentials.
- Keep GitHub token permissions scoped to the job. Release publishing needs write access only on version tags.
- Keep artifact names and release download links synchronized. Review tag builds separately when changing the version handling or source archive.

- Factory agents keep read-only tokens and write only through bounded safe outputs. Never grant a model merge/tag/release permissions.
- Privileged workflow_run/pull_request_target jobs check out the default branch and never execute PR code or extract artifact paths. Bind checks, approvals and images to the current head SHA.
- Keep owner authorization, the two-round fix budget, shadow rollout and release:none defaults in the deterministic policy. Update tests when changing them.
- Compile gh-aw sources with the version/action commit in docs/SOFTWARE_FACTORY.md and commit the lock files.
