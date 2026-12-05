# Cockpit website

Open the [home page](out/index.html) or the [feature directory](out/funktionen.html) locally. The [English home page](out/en/index.html) and [English feature directory](out/en/features.html) have their own URLs. Each page links to its translation and the combined legal and privacy page in its language. The site uses plain HTML, CSS and JavaScript. All screenshots, styles and navigation assets are included in [out](out/). Edit the files there directly.

## Deployment

For OpenAI Sites, use `src/website` as the project root. The [hosting manifest](.openai/hosting.json) binds it to the registered Cockpit Site and declares `out` as the static directory. The publishable files are already in place. No install or build command is required. To deploy from Codex, request publication of this directory to its registered Site.

For other static hosts, publish the contents of `out/` with `index.html` at the site root. Navigation and assets use relative paths, including when hosting under a subdirectory.

## Operator and privacy

The iPhone and Mac app privacy policy has a stable URL in [German](out/app-datenschutz.html) and [English](out/en/app-privacy.html). Both are linked from the site footer. Update both language versions when the app’s data handling changes.

The German and English legal notices use the operator’s [published contact details](https://www.johannes-bauer.dev/rechtliches). Before publishing, complete the hosting paragraphs in both privacy notices with the actual hosting arrangement, log retention and applicable international transfer information.

## Content and screenshots

The feature descriptions follow the [workflow inventory](../../docs/contributing/workflow-coverage.md), [import coverage](../../docs/guides/import-formats.md) and [Mac real estate guide](../macOS/CockpitApp/Features/RealEstate/README.md).

The home pages show the Mac and iPhone portfolio overviews for 6 November 2026. Each language version uses native screenshots captured with the matching app language, including the full-size image links. The Mac images come from the signed debug app. The iPhone images come from the iOS Simulator. Both runs use the generated Cockpit-Demo.xml portfolio, with the dedicated synthetic real estate and statement fixtures for those workflows. For the iPhone run, the simulator app was given the demo XML as its sample portfolio. See the [capture notes](../../docs/contributing/screenshots.md) for the scene catalog.

## Downloads

Both download pages read the public Cockpit GitHub release feed and select the highest stable version with an uploaded, nonempty, version-matching Apple Silicon DMG. The latest download shows its file size. The version history shows the five most recent eligible versions, with the latest release expanded by default. Each entry links to its original GitHub release and to its matching source ZIP when available. Previous versions also have a direct DMG link.

To supply the highlights shown on both download pages, add these sections to the GitHub release description. Use up to three plain-text bullets per language.

```markdown
### Highlights (DE)

- Einzelne Sparplanmonate auf Mac und iPhone buchen.

### Highlights (EN)

- Record individual investment plan months on Mac and iPhone.
```

The site prefers highlights in the page language, followed by localized highlights already embedded in the page. It can also display English highlights or the first three entries under GitHub's generated `What's Changed` heading. Highlights are rendered as plain text, and the original GitHub notes remain available through the release link.

If GitHub is unavailable or JavaScript is disabled, both pages show the verified downloads and highlights embedded in their HTML. Refresh both static fallbacks when updating the website for a new release.

The iPhone and Mac builds share App Store ID 6842915058. The Store cards use the newest release that [the publication workflow](../../.github/workflows/release-publication.yml) has marked available on both platforms. Publishing that release updates the version, DMG link, release history, and Store cards on both download pages. The release metadata is loaded on page visits, so routine releases use the existing website deployment.
