# Continuous integration and releases

[The native workflow](workflows/native.yml) checks macOS and builds iPhone simulator and device targets for pull requests targeting `main`, using public fixtures and unsigned iPhone builds. The simulator job runs the iPhone UI suite on a disposable device; local Mac runners need full Xcode and an installed iOS Simulator runtime. The existing required `native` status combines both platforms with planning and tooling. Merging or pushing directly to `main` does not start another build. GitHub's rules for `main` control whether the `native` status and a review approval are required to merge.

Version tags start the release build. Packaging runs upload the Apple Silicon disk image and matching source archive as workflow artifacts. The iPhone jobs are verification only; they do not produce a signed iPhone release or submit to TestFlight.

## Start a release

As repository owner, push a new `vMAJOR.MINOR.PATCH` tag on a commit from `main` that includes the release workflow. For example, from a checkout with the latest `origin/main`:

```sh
git fetch origin main
git tag -a v0.4.5 origin/main -m "Cockpit 0.4.5"
git push origin refs/tags/v0.4.5
```

Use an unused version for each release. The tag supplies the app version and triggers the full checks on the local Linux and Apple Silicon runners. After the checks pass, a local Linux runner publishes `Cockpit-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and `Cockpit-Quellcode.zip` to GitHub Releases.

To build and publish an existing tag using the current workflow, open **Actions → Native macOS and iPhone quality gate → Run workflow** as the repository owner, select `main`, and enter the tag in `release_tag`. The workflow resolves the tag to its original commit, checks it against `main`, and runs all release checks on the local runners.

To test packaging without publishing, choose a branch in **Run workflow**, select `mode: package` and `runner: self-hosted`, and leave `release_tag` empty. See the [development guide](../docs/DEVELOPMENT.md) for runner requirements and local verification.

The [software factory guide](../docs/SOFTWARE_FACTORY.md) describes setup, labels, owner authorization, shadow review, deterministic merge/tagging, screenshots on all PRs and monthly upstream analysis. Repository secrets/settings and hosted rollout trials are required before activation.
