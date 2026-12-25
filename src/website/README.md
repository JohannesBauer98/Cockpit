# Cockpit website

Open the [home page](out/index.html) or the [feature directory](out/funktionen.html) locally. The [English home page](out/en/index.html) and [English feature directory](out/en/features.html) have their own URLs. Each page links to its translation and the combined legal and privacy page in its language. The site uses plain HTML, CSS and JavaScript. All screenshots, styles and navigation assets are included in [out](out/). Edit the files there directly.

## Deployment

For OpenAI Sites, use `src/website` as the project root. The [hosting manifest](.openai/hosting.json) binds it to the registered Cockpit Site and declares `out` as the static directory. The publishable files are already in place. No install or build command is required. To deploy from Codex, request publication of this directory to its registered Site.

For other static hosts, publish the contents of `out/` with `index.html` at the site root. Navigation and assets use relative paths, including when hosting under a subdirectory.

## Operator and privacy

The iPhone and Mac app privacy policy has a stable URL in [German](out/app-datenschutz.html) and [English](out/en/app-privacy.html). Both are linked from the site footer. Update both language versions when the app’s data handling changes.

The German and English legal notices use the operator’s [published contact details](https://www.johannes-bauer.dev/rechtliches). Keep both notices in sync with the ChatGPT Sites hosting arrangement, Cloudflare delivery, retention criteria and international transfer safeguards. Revisit them if the provider, agreement or logging configuration changes.

## Content and screenshots

The feature descriptions follow the [workflow inventory](../../docs/contributing/workflow-coverage.md), [import coverage](../../docs/guides/import-formats.md) and [Mac real estate guide](../macOS/CockpitApp/Features/RealEstate/README.md).

The home and feature pages use localized Mac and iPhone screenshots from the 1.0 Store preparation, with synthetic portfolios. The homepage uses the current Mac property cash flow capture. Planning shows the Mac allocation view. The earlier combined overview and iPhone plan sheet images are retained for existing links. Use fresh captures in both languages before featuring those scenes again. See the [capture notes](../../docs/contributing/screenshots.md) for the scene catalog.

Keep the same section IDs and topic destinations in both languages. The comparison links to the seven feature topics. The FAQ links to the platform guides on the download page, which include links to the longer English guides. Match action labels to AppContracts and distinguish a linked file from a backup copy.

## Downloads

During Apple review, the two home pages link to the Mac and iPhone availability sections on the corresponding download page. The embedded v1.0 entry uses the Git tag v1.0.0 and compares against v0.5.6, the last public stable release. The GitHub feed supplements this entry with up to five other published stable releases. The embedded entries remain visible when JavaScript or GitHub is unavailable.

Once both apps are live, update the availability text in the root README and both quickstarts. Confirm the Store URLs for record 6849798180. Replace the review messages and metadata in both download pages, restore the Store links and remove the pinned entry’s data-review attribute. Give that entry the standard published release markup, date and links. Keep its data-version aligned with the three-part GitHub tag.

To supply the highlights shown on both download pages, add these sections to the GitHub release description. Use up to three plain-text bullets per language.

```markdown
### Highlights (DE)

- Einzelne Sparplanmonate auf Mac und iPhone buchen.

### Highlights (EN)

- Record individual investment plan months on Mac and iPhone.
```

The site prefers highlights in the page language, followed by localized highlights already embedded in the page. It can also display English highlights or the first three entries under GitHub's generated `What's Changed` heading. Highlights are rendered as plain text, and the original GitHub notes remain available through the release link.
