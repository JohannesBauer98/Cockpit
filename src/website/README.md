# Cockpit website

Open the [home page](out/index.html) or the [feature directory](out/funktionen.html) locally. The German site uses plain HTML, CSS and JavaScript. All screenshots, styles and navigation assets are included in [out](out/). Edit the files there directly.

## Deployment

For OpenAI Sites, use `src/website` as the project root. The [hosting manifest](.openai/hosting.json) binds it to the registered Cockpit Site and declares `out` as the static directory. The publishable files are already in place. No install or build command is required. To deploy from Codex, request publication of this directory to its registered Site.

For other static hosts, publish the contents of `out/` with `index.html` at the site root. Navigation and assets use relative paths, including when hosting under a subdirectory.

## Content and screenshots

The feature descriptions follow the [workflow inventory](../../docs/contributing/workflow-coverage.md), [import coverage](../../docs/guides/import-formats.md) and [Mac real estate guide](../macOS/CockpitApp/Features/RealEstate/README.md).

The [website images](out/images/) come from [Cockpit’s public image library](../../docs/images/). The macOS screenshots show native Cockpit views. The iOS screenshots show the iPhone app in the simulator. Both use synthetic portfolio data. See the [capture notes](../../docs/contributing/screenshots.md) for the documented scenes.
