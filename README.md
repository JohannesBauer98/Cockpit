<p align="center">
  <img src="docs/images/app-icon.png" alt="Cockpit Portfolio app icon" width="72">
</p>

<h1 align="center">Cockpit Portfolio</h1>

<p align="center">Track investments, cash and dividends on Mac and iPhone. Keep your portfolio in a local file you control.</p>

<p align="center">
  <a href="https://github.com/JohannesBauer98/Cockpit/releases/latest"><img alt="Download the latest macOS release" src="https://img.shields.io/badge/macOS_release-Download-214f43"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-222222?logo=apple">
  <img alt="iPhone with iOS 17 or later" src="https://img.shields.io/badge/iPhone-iOS_17%2B-222222">
</p>

<p align="center">
  <a href="https://www.cockpit-portfolio.johannes-bauer.dev/en/"><strong>Website (English)</strong></a> ·
  <a href="https://www.cockpit-portfolio.johannes-bauer.dev/">Website (Deutsch)</a> ·
  <a href="https://www.cockpit-portfolio.johannes-bauer.dev/en/download">Downloads</a> ·
  <a href="docs/README.md">Documentation</a>
</p>

<p align="center">
  <a href="src/website/out/images/mac-overview-en.png"><img src="src/website/out/images/mac-overview-en.png" alt="Mac portfolio overview with total assets, return and holdings" width="540"></a>
  <a href="src/website/out/images/iphone-overview-en.png"><img src="src/website/out/images/iphone-overview-en.png" alt="The same demo portfolio on iPhone, with its value chart and positions" width="156"></a>
</p>

## What you can do

- **Follow your returns.** Compare performance with a benchmark, see when dividends arrived and trace a payment back to the transaction.
- **Manage your portfolio.** Review account balances and securities, compare holdings with your target allocation and book a monthly investment plan.
- **Import your records.** Preview supported bank statements, check for duplicates and choose the destination account before saving. Cockpit also reads Portfolio Performance XML, CSV files and selected Interactive Brokers Flex records. [Supported formats](docs/guides/import-formats.md)
- **Include property on Mac.** Track rent, operating costs and loan repayments alongside your investments. The combined overview brings securities, cash, property values and mortgage debt together at one valuation date.

Explore each workflow with native Mac and iPhone screenshots in the [feature guide](https://www.cockpit-portfolio.johannes-bauer.dev/en/features).

## Get started

| Platform | Requirements | First steps |
| --- | --- | --- |
| Mac | macOS 14 or later on Apple silicon for the downloadable DMG | Download the Apple silicon DMG from the [latest macOS release](https://github.com/JohannesBauer98/Cockpit/releases/latest), drag **Cockpit** to **Applications**, then create a portfolio file. The quickstart covers installation and the first-launch prompt for the ad hoc signed build. [Mac quickstart](docs/QUICKSTART.md) |
| iPhone | iOS 17 or later | Choose **Open example portfolio** to explore the app with sample data. Check App Store availability or run the app in Xcode. [Download options](https://www.cockpit-portfolio.johannes-bauer.dev/en/download) · [iPhone setup](src/iOS/README.md) |

Both apps support English and German. Each portfolio is a SQLite file and works without a Cockpit account. For optional online quotes, exchange rates and dividends, Cockpit contacts the selected providers and stores credentials in the system Keychain. To use the same file on both devices, keep it in iCloud Drive, edit on one device at a time and let it finish syncing before switching. [Portfolio files and backups](docs/guides/portfolios.md)

## Coming from Portfolio Performance

Cockpit is an independently maintained fork of [Portfolio Performance](https://github.com/portfolio-performance/portfolio) 0.90.0, with native SwiftUI interfaces and shared Swift portfolio logic. To migrate, save an unencrypted XML copy (format 70), create a Cockpit portfolio on Mac and choose **File → Import PP XML …**. Keep the original file and a separate backup. An unchanged import can be exported byte for byte. After edits, preservation depends on the fields involved. [XML preservation rules](docs/contributing/architecture.md#xml-and-legacy-data)

## Development

On a Mac with Python 3, Swift 6.1 or later and the Apple developer tools, run this command from the repository root to open an isolated development build.

```sh
python3 tools/dev.py open
```

For the iPhone app, open `src/iOS/CockpitPhone.xcodeproj` in Xcode and run the `CockpitPhone` scheme on an iPhone simulator. The development guides cover the source layout, manual checks and comparisons with the upstream reference implementation. [Development guide](docs/contributing/development.md) · [Verification guide](docs/contributing/verification.md)

## License and attribution

Cockpit Portfolio is distributed under the Eclipse Public License 1.0 unless otherwise noted. Each release includes the matching application source as `Cockpit-Quellcode.zip`. Upstream attribution and third-party terms are recorded in the project notices. [License](LICENSE) · [Notices](NOTICE) · [GitHub releases](https://github.com/JohannesBauer98/Cockpit/releases)
