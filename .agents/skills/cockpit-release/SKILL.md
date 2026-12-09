---
name: cockpit-release
description: Trigger, monitor, or resume a Cockpit Portfolio release through the iPhone and Mac App Stores, the matching GitHub source release, and the download website. Use when asked to release, tag, or check a specific Cockpit version.
---

# Cockpit release

For current releases, follow the [manual release runbook](../../../.github/WORKFLOWS.md)
and [download website guide](../../../src/website/README.md). Version tags on
the current source tree do not trigger builds, uploads or publication.

The Actions procedure below is historical. Use it to interpret existing runs
for older tags, with the runbook from the tagged revision.

## Trigger or identify the release

1. Use the requested `MAJOR.MINOR.PATCH` version, and derive its `v` tag.
   Check `git status --short`, fetch `origin/main` and tags, and inspect the
   remote tag and GitHub release. Preserve local work. Verify the commit
   belongs to remote `main` and contains the release workflows.
2. Push a fresh tag only when the user asks to start that release. Confirm
   the GitHub identity is `JohannesBauer98`, then create and push the normal
   annotated version tag as shown in the runbook. The tag starts the native
   checks, Mac DMG and source archive, and signed Store builds for both platforms.
3. If the tag exists, keep its commit and use the existing release and runs.
   When the request is a status check, read the current runs and assets.

## Follow the builds and Store versions

1. Find the tag's run with `gh run list --workflow macOS.yml --branch "$tag"`.
   When monitoring, follow it with `gh run watch RUN_ID --exit-status`. Check
   the native gate, the staged DMG and ZIP, and both Store upload jobs. Record
   the version and build number from each upload summary.
2. If the release workflow fails, inspect its logs and rerun its failed jobs
   after correcting the cause. The draft is staged after both Store jobs
   succeed. The release workflow’s manual Store operation accepts the original tag and a
   platform for follow-up uploads. Use `prepare-version` for a missing App
   Store version after a successful upload. If the tagged source predates a
   platform or Apple has closed the version, report the mismatch before
   selecting another source or version.
3. Check processing and version status in App Store Connect. The
   `inspect-version` operation reads both Store states through Actions.
   Select the processed build with the recorded build number for each
   platform. Complete the listing and any declarations, submit for review,
   and release the approved versions as authorized. Surface outstanding
   App Review or account-holder actions.
4. If the native gate passed and a separate Store run completed the uploads,
   recover the GitHub draft from the original tag run with
   `recover-native-run`. The release runbook has the dispatch command.

## Follow publication

1. Scheduled runs of the release workflow check both App Stores twice an hour. The release workflow
   publishes the GitHub draft once both platform versions are available and
   the versioned assets and tag match. To run the same check immediately,
   dispatch `macOS.yml` with `operation=publish` for the existing tag using the command
   in the runbook. Follow that run and read its summary.
2. Verify the GitHub release is public and contains the nonempty DMG and
   source ZIP. Open the German and English download pages and verify the
   version, DMG URL, history entry, and Store links. Routine releases use
   the existing Sites deployment.
3. Report the tag and commit, Actions and GitHub Release links, each Store
   state, and the website status. If Apple review or another external action
   is pending, report the current state and what will trigger publication.
