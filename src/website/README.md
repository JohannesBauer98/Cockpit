# Cockpit website design draft

Open [the German design preview](de/entwurf.html) directly in a browser from this checkout. The photographs of the interfaces are the repository's existing synthetic portfolio screenshots. Select an image to inspect the full-size view.

The proposed page follows three questions a portfolio owner might bring to Cockpit. It opens with Mac and iPhone side by side, walks through net worth, statement review and target allocation, then explains local files and device handoff. The combined real estate view is identified as a Mac feature. The navigation, system typography, adaptive teal and opaque report surfaces follow the native workbench. On narrow screens the walkthrough follows a single reading order.

## Handoff for Sites

After design approval, use this directory as the static Site project. Prepare a self-contained `dist/index.html` with its styles and selected images under `dist/`. The review file links to images and an import guide in the surrounding checkout. Package the images locally and provide a published guide destination for that link. Register the Site and set its returned project ID and `static.directory` (`dist`) in `.openai/hosting.json` before deployment.
