# Cockpit website

Open the [home page](out/index.html) or the [feature directory](out/funktionen.html) locally. The [English home page](out/en/index.html) and [English feature directory](out/en/features.html) have their own URLs. Each page links to its translation and the combined legal and privacy page in its language. The site uses plain HTML, CSS and JavaScript. All screenshots, styles and navigation assets are included in [out](out/). Edit the files there directly.

## Deployment

For OpenAI Sites, use `src/website` as the project root. The [hosting manifest](.openai/hosting.json) binds it to the registered Cockpit Site and declares `out` as the static directory. The publishable files are already in place. No install or build command is required. To deploy from Codex, request publication of this directory to its registered Site.

For other static hosts, publish the contents of `out/` with `index.html` at the site root. Navigation and assets use relative paths, including when hosting under a subdirectory.

## Operator and privacy

The German and English legal notices use the operator’s [published contact details](https://www.johannes-bauer.dev/rechtliches). Before publishing, complete the hosting paragraphs in both privacy notices with the actual hosting arrangement, log retention and applicable international transfer information.

## Content and screenshots

The feature descriptions follow the [workflow inventory](../../docs/contributing/workflow-coverage.md), [import coverage](../../docs/guides/import-formats.md) and [Mac real estate guide](../macOS/CockpitApp/Features/RealEstate/README.md).

The landing pages pair the Mac overview and iPhone performance chart in the selected language. Their four original PNG files come from the December 4, 2026 Store candidate captures (Mac overview scene and iPhone 17 Pro Max simulator performance scene). The remaining [website images](out/images/) come from [Cockpit’s public image library](../../docs/images/). The macOS screenshots show native Cockpit views. The iOS screenshots show the iPhone app in the simulator. Both use synthetic portfolio data. See the [capture notes](../../docs/contributing/screenshots.md) for the documented scenes.

## Downloads

Both download pages link directly to the versioned macOS DMG. Update the version and URL together when adopting a new GitHub release. The repository currently requires access. The iPhone and Mac archives share App Store ID 6842915058. Replace each pending store status with its product link once the corresponding platform is publicly available.
