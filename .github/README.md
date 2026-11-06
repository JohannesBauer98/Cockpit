# Continuous integration and releases

[The macOS workflow](workflows/native.yml) checks Factory evidence, runs the native and view assertions with public fixtures, and builds the Apple Silicon disk image. It runs on pushes to main, pull requests, version tags, and manual dispatch. Each successful run uploads the disk image and source archive as workflow artifacts.

Pushing a `vMAJOR.MINOR.PATCH` tag supplies the app version from the tag. After checks pass, the release job publishes the disk image and matching source archive to GitHub Releases. See the [development guide](../docs/DEVELOPMENT.md) for local verification and packaging.
