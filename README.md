<p align="center">
  <img src="docs/images/app-icon.png" alt="Cockpit app icon" width="96">
</p>

<h1 align="center">Cockpit</h1>

<p align="center">A native Mac and iPhone portfolio tracker, local-first and compatible with Portfolio Performance XML.</p>

<p align="center">
  <a href="https://github.com/JohannesBauer98/Cockpit/releases/latest"><img alt="Latest release" src="https://img.shields.io/badge/Latest_release-Downloads-214f43"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-222222?logo=apple">
  <img alt="iPhone with iOS 17 or later" src="https://img.shields.io/badge/iPhone-iOS_17%2B-222222">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple_Silicon-arm64-222222">
  <a href="https://github.com/JohannesBauer98/Cockpit/actions/workflows/native.yml"><img alt="Native macOS and iPhone quality gate" src="https://github.com/JohannesBauer98/Cockpit/actions/workflows/native.yml/badge.svg"></a>
</p>

![Cockpit Overview with an example portfolio](docs/images/overview.png)

## What is Cockpit?

Cockpit is an independent native reimplementation of [Portfolio Performance](https://www.portfolio-performance.info/) 0.90.0 for macOS and iPhone. It combines a newly built SwiftUI interface with application logic reimplemented in Swift, using PP 0.90.0's functionality, financial rules and import behavior as the reference. Cockpit has been developed further on that foundation with its own interface, architecture and additional features.

Each portfolio lives in its own local SQLite file; no cloud storage or account is required. Import and export unencrypted Portfolio Performance 0.90.0 XML to move between applications.

Financial calculations and import rules are checked against the original PP 0.90.0 implementation within the [documented verification scope](docs/VERIFICATION.md). Full feature parity is not established; see [Coming from Portfolio Performance](#coming-from-portfolio-performance) for compatibility and migration limits. Cockpit is an independent project and is not affiliated with Portfolio Performance.

## Features

- **Portfolio & ledger:** securities, cash accounts, securities portfolios, weighted account groups, watchlists, and a transaction journal with undo/redo and a 30-step history.
- **Analysis:** Overview, performance and trade reports, risk and return analysis, allocation and rebalancing, payments and dividend matrices, and configurable dashboards with heatmaps.
- **Planning:** investment plans with a preview of scheduled transactions.
- **Market data:** quote providers including ECB, Eurostat, Finnhub and AMFI; DivvyDiary dividend data; ECB exchange rates; API keys stored in the system Keychain; and a currency calculator. Provider access may require credentials.
- **Import & export:** PP XML round trips; PDF statement previews with duplicate detection across 142 PP adapter families, including Trade Republic, Comdirect, Deutsche Bank and Flatex; CSV workflows for transactions, holdings, securities and quotes; and selected Interactive Brokers Flex records. Coverage varies by layout and record type; see [import boundaries](docs/IMPORT_GAPS.md).
- **Data safety:** local portfolio files, separate database backups, XML export to a distinct destination, and a privacy toggle for displayed financial values.
- **Language:** English and German, selectable in Settings.

The list describes Cockpit’s feature set. See the [iPhone guide](native/iOS/README.md) for the current scope and setup.

## macOS screenshots

Screenshots use example data in an isolated database. Click an image to inspect it at full size.

| Overview | Dashboards |
| --- | --- |
| [![Portfolio overview](docs/images/overview.png)](docs/images/overview.png) | [![Configurable dashboard](docs/images/dashboards.png)](docs/images/dashboards.png) |
| **Allocation & rebalancing** | **Payments** |
| [![Allocation and rebalancing](docs/images/allocation.png)](docs/images/allocation.png) | [![Payments and dividend matrix](docs/images/payments.png)](docs/images/payments.png) |
| **Statement import preview** | **Security details** |
| [![PDF statement import preview](docs/images/pdf-import.png)](docs/images/pdf-import.png) | [![Security details and price chart](docs/images/security.png)](docs/images/security.png) |

## Downloads

Open the [latest Cockpit release](https://github.com/JohannesBauer98/Cockpit/releases/latest) for the release notes. Under **Assets**, you’ll find the Apple Silicon DMG and the matching source archive (`Cockpit-Quellcode.zip`).

## macOS installation

Requires **macOS 14 or later** and an **Apple Silicon Mac** for the published build.

1. Download the Apple Silicon DMG from [Downloads](#downloads).
2. Open it and drag **Cockpit** into **Applications**.
3. Open Cockpit from Applications.

### If macOS blocks the first launch

**The published build is ad hoc signed and is not notarized by Apple.** It has no Apple-verified Developer ID signature. macOS Gatekeeper may therefore block it with a message such as “Apple could not verify that Cockpit is free of malware.”

If you trust this release and want to open it:

1. Drag Cockpit from the DMG into **Applications**, then try opening it.
2. Dismiss the warning.
3. Open **System Settings → Privacy & Security** and scroll to **Security**.
4. Click **Open Anyway** next to the message about Cockpit, authenticate if requested, and confirm **Open**.

macOS saves this exception for subsequent launches. See [Apple's instructions](https://support.apple.com/en-us/102445). Newly built DMGs and build packages also include [macOS First Launch.txt](docs/macos-first-launch.txt) with these steps. If the warning says the app is damaged or will damage your computer, report the exact wording so it can be investigated.

Downloads from a private release require repository access.

## Getting started on Mac

On a fresh installation, an optional six-step tour introduces local portfolio files, the overview, import review and analysis in about 2½ minutes. The tour uses a read-only sample and can be skipped or replayed from **Help → Replay Tour**.

1. Choose **New Portfolio File …** and create a local SQLite file.
2. Choose **File → Import PP XML …** and select an unencrypted PP XML file. Import copies the data into the database and preserves the source file.
3. Explore **Overview**, select a reporting period and scope, and inspect holdings and transactions.
4. In **Import & Export**, select a statement PDF, assign its destinations, review the preview and duplicates, then apply the selected records.
5. Use the **File** menu to create a separate database backup or export PP XML to a new path.

The [quickstart](docs/QUICKSTART.md) covers setup, statement review and market-data status in more detail.

## Getting started on iPhone

Cockpit for iPhone targets iOS 17 and later and can be run from Xcode. See the [iPhone build and portfolio guide](native/iOS/README.md) for simulator setup, development signing, and how to move a portfolio using Files. The iPhone target is separate from the published Mac DMG.

## Coming from Portfolio Performance

Cockpit uses PP 0.90.0 XML format 70 for interchange. It preserves modeled securities, accounts, portfolios, transactions and their references, together with supported settings and otherwise unknown XML metadata. An unchanged imported XML document can be exported byte for byte. Edits rebuild references and are checked for XML compatibility; transformations that cannot preserve the source reliably are rejected.

Full product parity is not established. Some statement layouts, CSV fields, Flex record types and XML edits remain unsupported or protected. Read the [known import gaps](docs/IMPORT_GAPS.md) and [XML preservation rules](docs/ARCHITECTURE.md#xml-and-legacy-data) before migrating a working portfolio. **Encrypted XML is not supported**; save an unencrypted XML copy from PP first. Keep the original portfolio and a separate backup.

## Build from source

Use macOS, Swift 6.1 or newer, Python 3, and Apple Command Line Tools or Xcode. Run from the repository root:

```sh
python3 tools/dev.py open
```

Run the integrated checks with the public example portfolio:

```sh
python3 tools/dev.py verify
```

For iPhone, use full Xcode with iOS platform support:

```sh
python3 tools/build-phone.py
python3 tools/build-phone.py --sdk iphoneos
python3 tools/test-phone.py --create
```

The native CI gate checks macOS, builds for the iPhone simulator and device,
and runs the iPhone UI suite. Use the [workflow inventory](docs/IPHONE_PARITY.md)
when adding or changing a feature shared by the two apps.

The checks use the public example portfolio `reference/synthetic.xml`. Set `COCKPIT_EXAMPLE_XML` to check a different PP XML file; `VERMOEGEN_EXAMPLE_XML` remains a fallback for existing commands. See [Development](docs/DEVELOPMENT.md) for isolated sessions, screenshot capture and packaging, and [Verification](docs/VERIFICATION.md) for check scope and independent PP comparisons.

## Project structure

| Path | Responsibility |
| --- | --- |
| [native](native/README.md) | Shared Swift package, Mac app, CLI, and executable checks |
| [native/iOS](native/iOS/README.md) | iPhone Xcode app, resources, and build configuration |
| [tools](tools/README.md) | Build, packaging, evidence checks, and PP reference runners |
| [docs](docs/README.md) | Architecture, development, verification, and installation |
| [reference](reference/README.md) | Public fixtures and independent PP comparisons |
| [factory](docs/FACTORY.md) | Module ownership, scaffolding, and generated check catalogs |
| [.github](.github/WORKFLOWS.md) | GitHub Actions checks and tagged releases |

## Privacy · Acknowledgements

Portfolio files and backups stay where you save them. Online quote, exchange-rate, dividend and security-search features contact their selected providers; optional provider authentication also uses the network. Credentials are stored separately in the system Keychain. There is no portfolio cloud sync or required Cockpit account.

Thanks to [Portfolio Performance](https://www.portfolio-performance.info/) and its contributors for the reference implementation, financial rules and public test fixtures that make independent comparisons possible.
