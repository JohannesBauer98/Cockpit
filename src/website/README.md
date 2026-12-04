# Cockpit website design draft

Open the [German landing page](de/entwurf.html) or the [feature directory](de/funktionen.html) directly in a browser. The landing page follows three portfolio workflows. The directory describes each feature by platform and links directly to individual topics.

## App screenshots

The files in `images/` are copies of the public app captures and icon from [the repository image library](../../docs/images/). The macOS screenshots show native Cockpit views. The iOS screenshots show the native iPhone app in the simulator. Both use synthetic portfolio data. Each screenshot caption identifies the platform and view, and each image opens at its original resolution. See the [capture notes](../../docs/contributing/screenshots.md) for the documented scenes.

The directory follows the [workflow inventory](../../docs/contributing/workflow-coverage.md), [import coverage](../../docs/guides/import-formats.md) and [Mac real estate guide](../macOS/CockpitApp/Features/RealEstate/README.md).

## Handoff for Sites

After design approval, prepare a static distribution containing the landing page, the feature directory, their stylesheet, the topic navigation script and the local images. Give the distribution a root index page. Register the Site and set its returned project ID and static directory in `.openai/hosting.json` before deployment.
