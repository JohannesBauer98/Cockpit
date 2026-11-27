<p align="center">
  <img src="docs/images/app-icon.png" alt="Cockpit app icon" width="96">
</p>

<h1 align="center">Cockpit</h1>

<p align="center">An open source Portfolio Performance fork with native apps for Mac and iPhone.</p>

<p align="center">
  <a href="https://github.com/JohannesBauer98/Cockpit/releases/latest"><img alt="Download the latest macOS release" src="https://img.shields.io/badge/macOS_release-Download-214f43"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-222222?logo=apple">
  <img alt="iPhone with iOS 17 or later" src="https://img.shields.io/badge/iPhone-iOS_17%2B-222222">
  <a href="https://github.com/JohannesBauer98/Cockpit/actions/workflows/macOS.yml"><img alt="Native macOS release" src="https://github.com/JohannesBauer98/Cockpit/actions/workflows/macOS.yml/badge.svg"></a>
</p>

<p align="center">
  <a href="#macos">macOS</a> ·
  <a href="#ios-iphone">iOS (iPhone)</a> ·
  <a href="#coming-from-portfolio-performance">Portfolio Performance migration</a> ·
  <a href="#development-and-verification">Development</a>
</p>

Cockpit is an independently maintained, unofficial fork of [Portfolio Performance](https://github.com/portfolio-performance/portfolio), based on version 0.90.0. It ports or reimplements the application logic in Swift and adds SQLite storage, transaction history with undo and redo, and statement import previews. The Mac and iPhone apps have their own SwiftUI interfaces and share the portfolio rules, reports, chart components, import services and storage. Both apps support English and German. On Mac, a combined overview brings securities, cash and real estate together, with dedicated workspaces for portfolios and accounts and for property management. The iPhone app provides the portfolio and account workflows on the go; real estate management is currently Mac-only.

Financial calculations and import rules are checked against the original PP 0.90.0 implementation within the [documented verification scope](docs/contributing/verification.md). Cockpit is not affiliated with the upstream project.

## macOS

**Requires macOS 14 or later.** The published disk image is for Apple Silicon Macs.

Start in **Combined overview** to see gross assets, confirmed mortgage debt, property equity and net worth at one valuation date. Use the sidebar or the workspace menu beside the brand to switch to portfolios and accounts or **Real estate**. Each workspace keeps its own sidebar layout.

- **Portfolios and accounts:** browse cash accounts and securities portfolios, open their balances, positions and recent transactions, and keep the portfolio's reference account visible separately. Record scoped transactions, edit accounts and create portfolios from the same workflow.
- **Analysis and planning:** configure dashboards, inspect performance and risk, review dividends, compare actual and target allocations, and manage investment plans. **Book month …** lets you select an investment plan month and book it today or on its scheduled date. Already booked months are marked; earlier open months remain open.
- **Real estate management:** manage properties, units, leases, monthly rent receivables, valuations, loans and construction milestones. Compare property values, debt, equity and cash flow, and follow construction payments and financing through handover. Missing valuations, loan balances or exchange rates remain visible as gaps in the combined report.
- **Property bookings:** use the property journal for rent, costs, settlements, loan payments and tax payments or refunds. **Record Transaction** opens one sheet with the property, booking type and matching fields. Link a matching existing account transaction without creating another one; unlinked property payments track property cash flow only. From cash-flow analysis, open the matching operating bookings or all bookings for the same period.
- **Statement review:** check destinations and duplicates in the import preview before committing bookings.

### macOS screenshots

The Mac screenshots use synthetic portfolios. Click an image to open it at full size.

| Combined overview | Portfolios and accounts |
| --- | --- |
| [![Combined overview with net worth and asset allocation](docs/images/mac-combined-overview-en.png)](docs/images/mac-combined-overview-en.png) | [![Account and portfolio browser with securities portfolio details](docs/images/mac-portfolios-accounts-en.png)](docs/images/mac-portfolios-accounts-en.png) |

| Property directory | Financing |
| --- | --- |
| [![Property directory with holdings and construction projects](docs/images/mac-real-estate-holdings-en.png)](docs/images/mac-real-estate-holdings-en.png) | [![Financing with confirmed balances and credit available](docs/images/mac-real-estate-loans-en.png)](docs/images/mac-real-estate-loans-en.png) |

| Property journal | Record a property transaction |
| --- | --- |
| [![Property journal with filters, transactions and account links](docs/images/mac-real-estate-bookings-en.png)](docs/images/mac-real-estate-bookings-en.png) | [![Property booking sheet with transaction type, amounts and account assignment](docs/images/mac-real-estate-booking-editor-en.png)](docs/images/mac-real-estate-booking-editor-en.png) |

| Property cash flow | Investment plan details |
| --- | --- |
| [![Property cash flow with period selection, chart and payment breakdown](docs/images/mac-real-estate-cash-flow-en.png)](docs/images/mac-real-estate-cash-flow-en.png) | [![Investment plan details with the next open date and Book month action](docs/images/mac-investment-plan-month-en.png)](docs/images/mac-investment-plan-month-en.png) |

### Install and try on Mac

1. Download the Apple Silicon DMG from the [latest macOS release](https://github.com/JohannesBauer98/Cockpit/releases/latest). **Assets** also contains the matching source archive, `Cockpit-Quellcode.zip`. Private releases require repository access.
2. Open the DMG, drag **Cockpit** into **Applications**, then open it from there.
3. The optional tour uses the real app. It shows empty views until you create or open a portfolio, and actions apply to the open portfolio. Choose **New Portfolio File …** to start. With a portfolio open, use **File → Import PP XML …** to copy data from an unencrypted Portfolio Performance file.
4. Use **Combined overview** for total assets, or switch to the portfolio workspace and open **Overview** to choose a period and scope and inspect holdings and transactions. Use **Import & Export** to review statements and the **File** menu to save a separate database backup.

See the [Mac quickstart](docs/QUICKSTART.md) for the walkthrough, statement review and market data setup.

#### If macOS blocks the first launch

The published build uses an ad hoc signature and is not notarized by Apple. If you trust the downloaded release, try opening Cockpit from **Applications** once, dismiss the warning, then go to **System Settings → Privacy & Security → Security** and select **Open Anyway**. Authenticate if asked and confirm **Open**. If macOS says the app is damaged or will damage your computer, report the exact message. See [Apple's instructions](https://support.apple.com/en-us/102445) and the bundled [macOS First Launch.txt](docs/macos-first-launch.txt).

### Build and test on Mac

From the repository root on a Mac with Python 3, Swift 6.1 or later, and Apple Command Line Tools or Xcode:

```sh
python3 tools/dev.py open
python3 tools/dev.py verify --platform macos
```

The first command builds and opens a debug app with an isolated data directory. The second runs the integrated Mac checks.

## iOS (iPhone)

**Requires iOS 17 or later.**

- **Portfolio and analysis:** overview, performance, dashboards and allocation, with touch controls for charts.
- **Portfolios and accounts:** browse cash accounts and securities portfolios, inspect balances, positions and recent transactions, edit their details and record scoped bookings.
- **Securities and planning:** holdings, quote history, transfers and investment plans, including **Book month …** with a selected plan month and today’s or the scheduled booking date.
- **Imports and backups:** review statements before import and back up or restore a local portfolio.

### iPhone screenshots

The iPhone simulator screenshots also use a synthetic portfolio.

| Portfolios and accounts | Account details | Book an investment plan month |
| --- | --- | --- |
| <a href="docs/images/iphone-accounts-en.png"><img src="docs/images/iphone-accounts-en.png" alt="iPhone account and securities portfolio directory with recent transactions" width="215"></a> | <a href="docs/images/iphone-account-detail-en.png"><img src="docs/images/iphone-account-detail-en.png" alt="iPhone account details and balance chart" width="215"></a> | <a href="docs/images/iphone-investment-plan-month-en.png"><img src="docs/images/iphone-investment-plan-month-en.png" alt="iPhone investment plan month and booking date selection" width="215"></a> |

## Shared features

- **Portfolio and ledger:** securities, cash accounts, securities portfolios, weighted account groups, watchlists, transaction history and undo/redo.
- **Analysis and planning:** performance and trade reports, risk and return, allocation and rebalancing, payments and dividends, configurable dashboards, and scheduled investment plans.
- **Market data:** security quotes, ECB exchange rates, and DivvyDiary dividends. Provider access can require credentials, which Cockpit stores in the system Keychain.
- **Import and export:** unencrypted PP XML, statement PDFs, CSV workflows for transactions, holdings, securities and quotes, and selected Interactive Brokers Flex records. Check [supported inputs and gaps](docs/guides/import-formats.md) for format-specific limits.
- **Linked portfolios:** open a standalone SQLite file in iCloud Drive on Mac and choose **Open linked portfolio** on iPhone to save to the same file. Work on one device at a time and let iCloud finish syncing before switching. [File and recovery instructions](docs/guides/portfolios.md).
- **Privacy:** separate database backups and a toggle to hide financial values. Portfolio files stay where you save them. Optional market data and provider authentication use the network. Cockpit does not require an account or cloud storage.

## Coming from Portfolio Performance

Cockpit exchanges unencrypted Portfolio Performance 0.90.0 XML (format 70). It preserves modeled securities, accounts, portfolios, bookings and references, along with supported settings and otherwise unknown XML metadata. An unchanged imported XML file can be exported byte for byte. Edits rebuild references and are checked against the [XML preservation rules](docs/contributing/architecture.md#xml-and-legacy-data).

Full compatibility with Portfolio Performance has not been established. Some statement layouts, CSV fields, Flex records and XML edits remain unsupported or protected. Save an unencrypted copy before importing and keep your original file and a separate backup.

## Development and verification

Tests and builds are manual: run `python3 tools/dev.py verify` when you want to test and build the affected apps, or explicitly ask the agent to run the desired scope. Feature implementation and PR creation do not require automatic checks or completion verification. See the [manual execution policy](docs/contributing/development.md#manual-execution-policy). Start with the [documentation index](docs/README.md), the [source layout](docs/contributing/architecture.md#source-layout) or the [PR and release guide](.github/WORKFLOWS.md). Tests use the public [synthetic portfolio](src/reference/fixtures/synthetic.xml).

## License

Cockpit is distributed under the [Eclipse Public License 1.0 (EPL-1.0)](LICENSE), unless otherwise noted. See [NOTICE](NOTICE) for upstream attribution and third-party terms. For a released build, download its matching application source (`Cockpit-Quellcode.zip`) from the corresponding [GitHub release](https://github.com/JohannesBauer98/Cockpit/releases).

Thanks to [Portfolio Performance](https://www.portfolio-performance.info/) and its contributors for the reference implementation, financial rules and public test fixtures that make independent comparisons possible.

## Privacy

Portfolio files and backups stay where you save them. Online quote, exchange-rate, dividend and security-search features contact their selected providers; optional provider authentication also uses the network. Credentials are stored separately in the system Keychain. Using iCloud Drive for a linked file is optional; no Cockpit account is required.
