# Cockpit for iPhone

Open `CockpitPhone.xcodeproj` in Xcode with iOS platform support. Run the
`CockpitPhone` scheme on an iPhone simulator. On a physical iPhone, select a
development team under Signing & Capabilities and run the same scheme. The
project targets iOS 17 or newer and links `CockpitPhoneUI` from the local Swift
package. The Mac remains a separate build.

Run an unsigned simulator build from the repository root:

```sh
python3 tools/build-phone.py
python3 tools/build-phone.py --sdk iphoneos
```

Build output stays in `.local/phone-iphonesimulator` or `.local/phone-iphoneos`. The device build validates compilation and metadata; running it on a physical iPhone requires signing through Xcode.

Use **Open example portfolio** for the public synthetic data.

## Open a copy or link a portfolio

```mermaid
flowchart TD
    File{"How should this portfolio open?"}
    File -->|Open a backup| Copy["Copy into Cockpit<br/>Edits stay in the copy"]
    File -->|Open linked portfolio| Link["Choose the shared<br/>SQLite file in Files"]
    Link --> Save{"Did the linked save succeed?"}
    Save -->|Yes| Switch["Wait for iCloud to sync<br/>before switching devices"]
    Save -->|No| Recover["Retry the save or<br/>open Recovered changes"]
```

To use one portfolio on Mac and iPhone, put a standalone Cockpit SQLite file
in iCloud Drive. If your portfolio is outside iCloud Drive, use **Database
backup** on Mac to save a complete snapshot there. Open the iCloud file on
Mac and choose **Open linked portfolio → Browse → iCloud Drive** on iPhone.
Choose the same file on both devices. Edits save back to that file. On iPhone,
the linked file status is in **More → Manage App → Settings**; on Mac it is
in the status bar. After saving, allow time for iCloud to upload before opening the file
on the other device. Close and reopen the portfolio to read the latest
available version.

Use one device at a time for edits. If the source changed or saving fails,
Cockpit keeps your edits under **Recent portfolios → Recovered changes**.
It does not merge edits from multiple devices. Retry a temporary save
failure from the linked file status or open the recovered changes and export
them as a separate file. Cockpit uses a private working file for SQLite and
removes it when a synced portfolio closes normally.

For an independent copy, use **Open a backup**. Older SQLite files in WAL
mode must first be opened with their original sidecars on the Mac, outside
iCloud Drive, and exported through **Database backup**.

At launch, Cockpit reopens the most recently opened portfolio, including a
linked file. If it cannot open the file, it shows the portfolio chooser so
you can locate it or choose another one. Use **More → Manage App → Switch
portfolio** to change or close a portfolio, locate a moved file, or remove a
recent entry. Closing keeps the chooser open for the current session.

Use the search button to open a screen, security, account, securities account
or transaction by name, identifier or booking details. When values are hidden,
search excludes amounts and notes. Manage provider credentials under
**More → Manage App → Settings → Quotes & providers → Provider API keys**.

Choose **Get started** from the portfolio screen or Settings to open the
same six topics as the Mac walkthrough. With a portfolio open, the iPhone
guide can take you directly to the related screen.

Choose **Open a backup** and use **Browse → Locations → iCloud Drive** or
**On My iPhone** in Files. If Files opens inside a folder, go back to the list
of locations. iCloud Drive must be enabled on the iPhone. Files downloads
the selected backup if needed, and Cockpit shows progress while it validates
and opens an independent local copy. The source backup remains unchanged. To replace the open portfolio, choose
**Restore current portfolio**, review the backup and confirm. Use
**Settings → History** to undo or redo the replacement.

The development target has all 15 main sections, shared reports, and local
backup and restore. Under **More → Manage App → Import & Export**, choose an
import format. CSV supports custom column headers, separators and saved
transaction mapping presets. For a Flex file containing multiple statements, choose a separate
cash destination for each source account and currency before opening the
preview. For statements with multiple currencies, map the alternate cash
accounts as needed. Review the destinations, warnings and duplicate rows
before applying an import.

Open **More → Dashboards** to create a dashboard, configure its widgets and
preview changes. Columns keep their saved order and appear one below the
other on iPhone. Use a widget’s actions to move it within or between columns.
Saved chart profiles are part of the portfolio: choose an asset profile in a
dashboard widget or a return profile under **Performance**.

Under **More → Accounts & Portfolios**, tap an account for its balance
history or a securities account for its positions and separate reference
account. These details keep their own scope when the overview is filtered.
Open the journal through **More → Portfolio → Transactions**, or open
**Transactions** from a detail to start with that account selected.
In the journal, the current scope is always visible. Open **Filters** for
transaction type, date and sort order. The journal groups entries by month
when sorted by date. Enter **Select transactions** to export or delete specific
rows. The deletion preview includes linked entries. Open a transaction to see
its amount, date and booking data together, with **Edit** as the primary action.
Open an account group to see its weighted balances and positions without
changing the overview scope.

When editing a transaction, find optional time and notes under **Additional
details**. Save and import actions stay at the bottom of their screens.
Check the selected files, destination accounts and count in the import
preview before applying it.

Under **More → Investment Plans**, set a monthly or weekly schedule for
a security purchase, inbound delivery, deposit, withdrawal or interest.
Review due dates before generating transactions. The plan detail links to
the generated transactions; deleting the plan keeps them in the journal.

Under **More → Watchlists**, open an individual list or **All Watchlists**.
Search by name or identifier when adding members. The combined view shows
each security once and uses the same inactive-security setting as the Mac.

Open a security and choose **Manage Quotes** to edit the separate latest
quote or add, replace and remove historical prices. If a historical date
already has a price, Cockpit asks before replacing it. **Security Events**
shows distributions and notes. Review the changes to earlier bookings
and quotes before confirming a stock split.

In **Securities**, switch between the directory and current holdings. Search
the local directory by name or identifier, or add a security manually. In
**Holdings**, the filters beside search open sorting and report settings. The
valuation date and scope are visible below the search row. A security detail
starts with the price chart, followed by holdings by portfolio. Tap or drag
across the chart to inspect a quote, or expand a portfolio row for cost and
gain. The chart period is independent of the portfolio valuation date.
Record a transaction or add an investment plan at the end of the page. Long
security names move within a single header line unless Reduce Motion is on.

Under **More → Settings → Quotes & providers**, update prices for the
portfolio, a watchlist or one security. **Data freshness** shows when quotes
and rates were checked. Import quote files from **Import & Export**.
**Portfolio Performance ID** is under **Connected accounts** in Settings.

Open the **Performance** tab to see the return chart with its period control,
followed by time-weighted return and IRR. The Overview remembers the last
reporting period. Use **Recalculate** in its report settings to recalculate
the report.

The [workflow inventory](../../docs/IPHONE_PARITY.md) records the remaining
differences and what has been verified.

[PhonePreviewScenes.swift](CockpitPhoneUI/Preview/PhonePreviewScenes.swift) lists the debug screenshot states. They use only
the bundled public synthetic XML and statement text, write to a disposable
directory, and skip background tasks and credential reads. For a complete
image gallery, run `python3 tools/capture-phone.py --help`.

Run `python3 tools/dev.py verify` from the repository root for the affected
apps. An iPhone-only change runs the simulator tests and device build without
starting the Mac app. Run `python3 tools/test-phone.py --create` to
exercise all discovered UI scenarios on two disposable iPhone simulators.
Xcode builds and signs the test products once so each simulator can use its
own Keychain. The tests use no Apple account and save separate XCTest result
bundles and logs under `.local/phone-tests`. Use `--workers 1` for a serial run
or `--only testMappedCSVImport` for a focused run. Use the local capture command
for screenshot evidence.
The runner prefers a standard iOS runtime when Xcode also has a runtime
dedicated to a particular device.
