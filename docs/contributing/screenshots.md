# Screenshots

Capture screens locally with synthetic data only when you choose to run the
commands or explicitly request capture from the agent. A feature or PR does
not require screenshot execution. CI does not capture or publish screenshots.

## Local screenshot scenes

Update the relevant scene in `ScreenshotScenes.swift` on Mac or
`PhonePreviewScenes.swift` on iPhone when changing a view. For requested capture,
build the affected app and select the scenes explicitly. Both commands capture
German and English by default with synthetic data. Capture shared UI changes
on both platforms unless the user narrows the scope.

```sh
python3 tools/dev.py build
python3 tools/capture-screenshots.py --list-scenes
python3 tools/capture-screenshots.py --scene dashboard --scene payments-matrix
python3 tools/build-phone.py
python3 tools/capture-phone.py --create --scene overview
```

Use an isolated database to exercise workflows and record interactive checks
separately from screenshot results.

The [iPhone preview catalog](../../src/iOS/CockpitPhoneUI/Preview/PhonePreviewScenes.swift) uses the bundled public XML and statement text in a disposable directory and skips background tasks and credential reads.

## README screenshots

Use only synthetic data for public images. `tools/prepare-screenshots.py` derives a
fixed demonstration from the public `src/reference/fixtures/synthetic.xml` skeleton, with
invented fund names, prices, cash flows, allocation targets and dashboard widgets.
It never reads local portfolios and refuses to overwrite its XML output.

```sh
python3 tools/prepare-screenshots.py
python3 tools/build-mac.py
open -n --env COCKPIT_DATA_DIR="$PWD/.local/screenshots" "$PWD/dist/Cockpit.app" \
  --args -interfaceLanguage en -AppleInterfaceStyle Light
```

Create a fresh `.local/screenshots/Demo.sqlite` in the file picker, then import
`.local/screenshots/Cockpit-Demo.xml`. Keep this database separate from the databases used by the checks. Use English, Light appearance, a 1360 × 900-point window, and a valuation date
of 6 November 2026. Overview uses **Return → 1Y**, the security chart uses **1Y**,
and Payments uses **All Time → Matrix**. Dashboard widgets retain their default
periods. For Allocation, choose **Classifications** and calculate rebalancing. The six README views are Overview, Dashboards, Allocation, Payments,
statement import preview, and a security's price chart. The PDF preview uses a
temporary text-based PDF rendered from the public synthetic fixture
`src/reference/cases/pdf/genobroker/synthetic-kauf-abgestimmt.txt`; no original bank
PDF or private data is used. This verifies that generated document's preview,
not the extraction layout of real bank PDFs.

Capture only the app window, without the desktop or other apps. The committed
content images omit the 52-point title bar and 23-point status bar and use
1360 × 825 pixels. The PDF dialog is centered on a neutral canvas of that size. On macOS,
`screencapture -o -l <window-id> <output.png>` can capture a chosen window without
its shadow; window IDs vary by session. Save PNGs under `docs/images/`, resize to
a common width, and optimize losslessly or with a visually checked palette,
aiming below 500 KB per image. Extract `app-icon.png` from the 256-pixel PNG
representation in `src/macOS/Resources/Cockpit.icns`; do not redraw the icon.
Inspect every final image and the README rendering before committing.
