---
name: cockpit-release
description: Prepare, trigger, resume, or publish a Cockpit Portfolio release across iPhone, Mac App Store, the macOS DMG on GitHub, and the download website. Use when asked to release, tag, or check a specific Cockpit version.
---

# Cockpit release

Read [.github/WORKFLOWS.md](../../../.github/WORKFLOWS.md) for signing, review,
and release commands. Read [src/website/README.md](../../../src/website/README.md)
when editing or publishing the download pages.

## Start or resume

1. Use the requested `MAJOR.MINOR.PATCH` version. Check `git status --short`,
   fetch `origin/main` and tags, and inspect the remote GitHub release and
   Actions runs for the version. Preserve existing work. Record the commit to
   release and verify that it is on remote `main`.
2. For a fresh coordinated release, confirm the version is unused, tag the
   selected commit with the `Cockpit-Store-Release: coordinated` trailer, and
   push that tag as `JohannesBauer98`. Follow the release workflow until the
   native checks, DMG and source ZIP, and both Store uploads report their
   status. The GitHub release remains a draft while Apple reviews the apps.
3. If the tag exists, keep its commit and reuse its release and Actions
   history. Resume an incomplete upload with the manual workflow for only
   the missing platform. Use `prepare-version` to create missing App Store
   records after a successful upload. If the tagged source predates a
   platform or Apple has closed the version, report the mismatch before
   selecting another source or version.
4. Verify the archive and signing results in Actions and the build processing
   and version records for iOS and macOS in App Store Connect. Use
   `inspect-version` for a read-only status check. Attach each processed
   build to the matching Store version and complete its listing and review
   information. Report any Apple requirements that need the account holder.

## Publish

1. When authorized, submit the prepared platform versions for App Review and
   release them after approval. Verify the publicly available version on both
   platform listings before publishing the coordinated GitHub draft.
2. Verify the GitHub draft has the matching nonempty DMG and source ZIP.
   Publish it as latest and confirm both assets are public. Retry only the
   failed operation and keep existing published assets and tags intact.
3. Check both live download pages. The version and DMG follow published
   stable GitHub releases. If the website needs a new fallback, bilingual
   highlights, or a Store availability change, update both languages and
   publish to the existing Sites project. Preserve the current audience.
4. Report the tag and commit, GitHub Release and Actions links, per-platform
   Store states, website URL, and any remaining action.
