<p align="center">
  <img src="docs/images/app-icon.png" alt="Cockpit app icon" width="96">
</p>

<h1 align="center">Cockpit</h1>

<p align="center">A native Mac and iPhone portfolio tracker with local files and Portfolio Performance XML import and export.</p>

<p align="center">
  <a href="https://github.com/JohannesBauer98/Cockpit/releases/latest"><img alt="Download the latest macOS release" src="https://img.shields.io/badge/macOS_release-Download-214f43"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-222222?logo=apple">
  <img alt="iPhone with iOS 17 or later" src="https://img.shields.io/badge/iPhone-iOS_17%2B-222222">
  <a href="https://github.com/JohannesBauer98/Cockpit/actions/workflows/native.yml"><img alt="Native macOS and iPhone quality gate" src="https://github.com/JohannesBauer98/Cockpit/actions/workflows/native.yml/badge.svg"></a>
</p>

<p align="center">
  <a href="#macos">macOS</a> ·
  <a href="#ios-iphone">iOS (iPhone)</a> ·
  <a href="#coming-from-portfolio-performance">Portfolio Performance migration</a> ·
  <a href="#development-and-verification">Development</a>
</p>

Cockpit independently reimplements portfolio tracking from [Portfolio Performance](https://www.portfolio-performance.info/) 0.90.0 in Swift. The two apps have their own SwiftUI interfaces and share the portfolio rules, reports, chart components, import services and SQLite storage. Each portfolio lives in a local file. Both apps support English and German.

## macOS

**Requires macOS 14 or later.** The published disk image is for Apple Silicon Macs.

Use the sidebar and keyboard shortcuts to move between the overview, accounts, securities and journal. Configure dashboards, inspect performance and risk, review dividend payments, or compare actual and target allocations. Import statements through a preview that lets you check destinations and duplicates before committing bookings.

### macOS screenshots

Screenshots use synthetic portfolios. Click any image to open it at full size.

| Overview | Dashboards |
| --- | --- |
| [![Mac portfolio overview](docs/images/overview.png)](docs/images/overview.png) | [![Mac dashboard with charts](docs/images/dashboards.png)](docs/images/dashboards.png) |
| **Allocation and rebalancing** | **Payments and dividends** |
| [![Mac allocation and rebalancing](docs/images/allocation.png)](docs/images/allocation.png) | [![Mac payments and dividend matrix](docs/images/payments.png)](docs/images/payments.png) |
| **Statement import preview** | **Security details** |
| [![Mac PDF statement import preview](docs/images/pdf-import.png)](docs/images/pdf-import.png) | [![Mac security details and price chart](docs/images/security.png)](docs/images/security.png) |

### Install and try on Mac

1. Download the Apple Silicon DMG from the [latest macOS release](https://github.com/JohannesBauer98/Cockpit/releases/latest). **Assets** also contains the matching source archive, `Cockpit-Quellcode.zip`. Private releases require repository access.
2. Open the DMG, drag **Cockpit** into **Applications**, then open it from there.
3. Try the optional tour with its read-only sample. To start tracking your own portfolio, choose **New Portfolio File …** and create a local database. Use **File → Import PP XML …** to copy data from an unencrypted Portfolio Performance file.
4. Open **Overview**, choose a period and portfolio scope, then inspect holdings and transactions. Use **Import & Export** to review statements and the **File** menu to save a separate database backup.

See the [Mac quickstart](docs/QUICKSTART.md) for the walkthrough, statement review and market data setup.

#### If macOS blocks the first launch

The published build uses an ad hoc signature and is not notarized by Apple. If you trust the downloaded release, try opening Cockpit from **Applications** once, dismiss the warning, then go to **System Settings → Privacy & Security → Security** and select **Open Anyway**. Authenticate if asked and confirm **Open**. If macOS says the app is damaged or will damage your computer, report the exact message. See [Apple's instructions](https://support.apple.com/en-us/102445) and the bundled [macOS First Launch.txt](docs/macos-first-launch.txt).

### Build and test on Mac

From the repository root on a Mac with Python 3, Swift 6.1 or later, and Apple Command Line Tools or Xcode:

```sh
python3 tools/dev.py open
python3 tools/dev.py verify
```

The first command builds and opens a debug app with an isolated data directory. The second runs the integrated Mac checks.

## iOS (iPhone)

**Requires an iPhone with iOS 17 or later.** The target is iPhone only. Build and install it from source with Xcode; the GitHub release provides a Mac DMG.

Use the **Overview**, **Securities** and **Transactions** tabs for daily tasks. **More** opens accounts, dashboards, performance, allocation, investment plans and imports. The iPhone uses the same report calculations and chart components as the Mac, with touch controls to inspect chart values. Its workflows include bookings and transfers, quote history, import previews with destination selection, and local database backup and restore. See the [iPhone guide](native/iOS/README.md) for the full workflow map.

### iPhone screenshots

These images show the app running on an iPhone simulator with synthetic data. Click an image to open it at full size.

| Overview | Performance |
| --- | --- |
| <a href="docs/images/iphone-overview.png"><img src="docs/images/iphone-overview.png" alt="iPhone overview with portfolio value and holdings" width="215"></a> | <a href="docs/images/iphone-performance.png"><img src="docs/images/iphone-performance.png" alt="iPhone performance report with a return chart" width="215"></a> |
| **Dashboards** | **Transactions** |
| <a href="docs/images/iphone-dashboards.png"><img src="docs/images/iphone-dashboards.png" alt="iPhone dashboard with portfolio widgets" width="215"></a> | <a href="docs/images/iphone-transactions.png"><img src="docs/images/iphone-transactions.png" alt="iPhone transaction journal with its active scope and filters" width="215"></a> |
| **Quote history** | **Statement import preview** |
| <a href="docs/images/iphone-quote-history.png"><img src="docs/images/iphone-quote-history.png" alt="iPhone quote history with separate latest and historical prices" width="215"></a> | <a href="docs/images/iphone-pdf-preview.png"><img src="docs/images/iphone-pdf-preview.png" alt="iPhone PDF import preview with the selected file and destination account" width="215"></a> |

### Run and try on iPhone

1. Clone or download this repository to your Mac and install Xcode with iOS platform support. Open [`native/iOS/CockpitPhone.xcodeproj`](native/iOS/CockpitPhone.xcodeproj) and select the **CockpitPhone** scheme.
2. **Simulator:** Select an iPhone simulator and press **Run**. **Your iPhone:** Pair it with the Mac, enable Developer Mode, select your development team under **Signing & Capabilities**, then select your iPhone and press **Run**. See Apple's [Xcode run guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices) and [Developer Mode instructions](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
3. Tap **Open example portfolio** to try the app without importing personal data. To bring a portfolio from Mac, export a standalone database backup on the Mac, then choose **Open a backup** on iPhone and select the copy in Files.
4. Explore the overview, inspect a security, or add a test transaction. To move your changes back, use **More → Import & Export → Database backup** and open the exported copy on the Mac. Each app works on its own copy; Cockpit does not sync live databases.

### Build and test the iPhone app

From the repository root, with full Xcode and an installed iOS Simulator runtime:

```sh
python3 tools/test-phone.py --create
python3 tools/build-phone.py --sdk iphoneos
```

The first command builds the app and runs UI tests on a disposable simulator. The second verifies an unsigned device build. Use Xcode signing and **Run** to install on your own iPhone. The [workflow verification inventory](docs/IPHONE_PARITY.md) records simulator coverage and what still needs a physical device or further verification.

## Shared features

- **Portfolio and ledger:** securities, cash accounts, securities portfolios, weighted account groups, watchlists, transaction history and undo/redo.
- **Analysis and planning:** performance and trade reports, risk and return, allocation and rebalancing, payments and dividends, configurable dashboards, and scheduled investment plans.
- **Market data:** security quotes, ECB exchange rates, and DivvyDiary dividends. Provider access can require credentials, which Cockpit stores in the system Keychain.
- **Import and export:** unencrypted PP XML, statement PDFs, CSV workflows for transactions, holdings, securities and quotes, and selected Interactive Brokers Flex records. Check [supported inputs and gaps](docs/IMPORT_GAPS.md) for format-specific limits.
- **Privacy:** separate database backups and a toggle to hide financial values. Portfolio files stay where you save them. Optional market data and provider authentication use the network. Cockpit does not require an account or cloud storage.

## Coming from Portfolio Performance

Cockpit exchanges unencrypted Portfolio Performance 0.90.0 XML (format 70). It preserves modeled securities, accounts, portfolios, bookings and references, along with supported settings and otherwise unknown XML metadata. An unchanged imported XML file can be exported byte for byte. Edits rebuild references and are checked against the [XML preservation rules](docs/ARCHITECTURE.md#xml-and-legacy-data).

Full compatibility with Portfolio Performance has not been established. Some statement layouts, CSV fields, Flex records and XML edits remain unsupported or protected. Save an unencrypted copy before importing and keep your original file and a separate backup.

## Development and verification

The [development guide](docs/DEVELOPMENT.md) explains local checks, isolated sessions, screenshots and packaging. The [native CI gate](.github/WORKFLOWS.md) checks the apps affected by a PR; shared changes verify both. Tests use the public [synthetic portfolio](reference/synthetic.xml). See the [verification guide](docs/VERIFICATION.md) for the scope of independent comparisons against Portfolio Performance.

| Path | Responsibility |
| --- | --- |
| [native/Modules/App](native/Modules/App) | Shared state, presentation, chart components and sessions |
| [native/Sources/CockpitApp](native/Sources/CockpitApp/README.md) | macOS app shell, navigation and feature views |
| [native/Sources/CockpitPhoneUI](native/Sources/CockpitPhoneUI/README.md) | iPhone interface and touch workflows |
| [native/iOS](native/iOS/README.md) | iPhone Xcode target, resources and UI tests |
| [native](native/README.md) | Swift package, portfolio libraries, CLI and executable checks |
| [tools](tools/README.md) · [reference](reference/README.md) | Build tooling, synthetic fixtures and independent comparisons |

Cockpit is independent and is not affiliated with Portfolio Performance. Thanks to the [Portfolio Performance](https://www.portfolio-performance.info/) contributors for the reference implementation and public test fixtures.
