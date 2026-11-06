# GitHub workflows

- Preserve the check order and synthetic fixture configuration. Keep workflows independent of local portfolio data and external account credentials.
- Keep GitHub token permissions scoped to the job. Release publishing needs write access only on version tags.
- Keep artifact names and release download links synchronized. Review tag builds separately when changing the version handling or source archive.
