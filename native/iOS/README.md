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

Use **Open example portfolio** for the public synthetic data. To bring a real
portfolio over, export a standalone database backup in Cockpit on Mac, then
open the backup through Files on iPhone. The app copies it into its own
container. To move edits back, choose **More → Import & Export → Database
backup**, choose a location in Files and wait for Cockpit to show the saved
filename. Open that copy on the Mac. Both apps use SQLite rollback journals
for active portfolios. On Mac, open an older WAL portfolio with its original
sidecars before sharing it so SQLite can merge pending changes. Copy files
only after closing the portfolio cleanly, or use the backup command to
share a consistent snapshot. The apps do not synchronize live databases.

Use **More → Settings → Switch portfolio** to close a portfolio, find a moved backup in
Files or remove a recent entry. Use the search button to open a screen, security,
account, securities account or transaction by name, identifier or booking
details. When values are hidden, search excludes amounts and notes.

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
backup and restore. Under **Import & Export**, choose an import format. CSV
supports custom column headers, separators and saved transaction mapping
presets. For a Flex file containing multiple statements, choose a separate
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
Open **Transactions** from a detail to start with that account selected.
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
valuation date and scope are visible below the search row. In a security
detail, expand a portfolio row for cost and gain. Tap or drag across the
price chart to inspect a quote. The chart period is independent of the
portfolio valuation date.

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

`PhonePreviewScenes.swift` lists the debug screenshot states. They use only
the bundled public synthetic XML and statement text, write to a disposable
directory, and skip background tasks and credential reads. For a complete
image gallery, run `python3 tools/capture-phone.py --help`.

Run `python3 tools/dev.py verify` from the repository root for the affected
apps. An iPhone-only change runs the simulator tests and device build without
starting the Mac app. Run `python3 tools/test-phone.py --create` to
exercise the app on a disposable iPhone simulator. Xcode signs the test app
locally so it can use that simulator's Keychain. The tests use no Apple
account and save their result bundles under `.local/phone-tests`. Use
`--only testMappedCSVImport` for a focused run. CI reuses the simulator build
for affected iPhone screenshots; see the `iphone-screenshots` artifact in
the native workflow run.
The runner prefers a standard iOS runtime when Xcode also has a runtime
dedicated to a particular device.
