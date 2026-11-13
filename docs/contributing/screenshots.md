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

Use `security-detail` for the Mac detail header and `security-edit`,
`security-edit-dark`, `security-edit-privacy`, and `security-new` for the
security editor.

Use `transactions-date-filter` and `transactions-date-filter-narrow` for the
Mac journal with an active custom range at standard and reduced widths.

Use `chart-profiles` on Mac and iPhone to see the profile editor with a
synthetic benchmark comparison. On Mac, `chart-profiles-dark` shows the same
editor in Dark appearance.

The [iPhone preview catalog](../../src/iOS/CockpitPhoneUI/Preview/PhonePreviewScenes.swift) uses the bundled public XML and statement text in a disposable directory and skips background tasks and credential reads.

## README screenshots

Use only synthetic data for public images. `tools/prepare-screenshots.py` derives a
fixed demonstration from the public `src/reference/fixtures/synthetic.xml` skeleton, with
invented fund names, prices, cash flows, allocation targets and dashboard widgets.
It never reads local portfolios and refuses to overwrite its XML output.

The November 13, 2026 README gallery uses the signed local debug build and
reproducible `readme-*` scenes. These load the generated XML into a disposable
SQLite database, set English or German explicitly, and use Light appearance.

```sh
python3 tools/prepare-screenshots.py
python3 tools/dev.py build
python3 tools/capture-screenshots.py --output work/runs/readme-captures \
  --scene readme-overview --scene readme-dashboard \
  --scene readme-allocation --scene readme-payments \
  --scene readme-security --scene readme-accounts \
  --scene readme-journal --scene readme-pdf-import
```

If `.local/screenshots/Cockpit-Demo.xml` already exists, reuse it rather than
rerunning the preparation command. The scenes use a valuation date of
6 November 2026, a one-year overview/security period, and the all-time payment
matrix. The dashboard uses the new two-column preset. The payment inspector
selects the most recent period containing payments; the journal selects the
latest transaction. Allocation shows classifications and actual/target values.

The PDF review scene parses the public synthetic statement text
`src/reference/cases/pdf/genobroker/synthetic-kauf-abgestimmt.txt` twice to
show duplicate review with invented filenames. It exercises the actual preview
view and parsed entries, **not PDF extraction or a real bank document**.

The eight README images map to `overview.png`, `dashboards.png`, `allocation.png`,
`payments.png`, `security.png`, `accounts.png`, `journal.png`, and `pdf-import.png`
in `docs/images/`. Use each scene's `@en.png` capture. The native content view is
1360 × 900 points and renders at 2720 × 1800 pixels; resize to 1360 × 900 pixels:

```sh
sips -Z 1360 work/runs/readme-captures/readme-overview@en.png \
  --out docs/images/overview.png
```

Images contain only the app content, including its status bar, without the
window title bar, desktop or other apps. Aim below 500 KB per image and inspect
every final image and the README rendering before committing. Capture manifests
and logs remain under `work/runs/`; private portfolios must never enter public
images. Keep the existing app icon and iPhone gallery unchanged for a Mac-only
update.
