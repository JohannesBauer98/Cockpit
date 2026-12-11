# Manage portfolios on Mac and iPhone

On Mac, follow the [quickstart](../QUICKSTART.md) to create a SQLite portfolio
or import an example. On iPhone, choose **Open example portfolio** to try the
bundled public data. Choose **Get started** from the portfolio screen or
Settings for the walkthrough; with a portfolio open, it can take you directly
to each screen.

## Review investment plan dates on Mac

Open **Investment Plans** and select a row to see its details. In the
inspector, set **Dates through** and choose **Check due dates**. Review the
listed dates before choosing **Generate transactions**. Use **Edit** at the
top of the inspector to change the plan.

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

The iPhone app can open a linked portfolio or a database backup that contains
real estate. Use the Mac to view and manage the properties. Changes to accounts
and securities on iPhone preserve the property records in the Cockpit database.
Use a Cockpit database backup to transfer those records because PP XML cannot
represent them.

Use one device at a time for edits. If the source changed or saving fails,
Cockpit keeps your edits under **Recent portfolios → Recovered changes**.
It does not merge edits from multiple devices. Retry a temporary save
failure from the linked file status or open the recovered changes and export
them as a separate file. Cockpit uses a private working file for SQLite and
removes it when a synced portfolio closes normally.

For an independent copy, use **Open a backup**. Older SQLite files in WAL
mode must first be opened with their original sidecars on the Mac, outside
iCloud Drive, and exported through **Database backup**.

In the Mac App Store build, create new databases in Cockpit's suggested
**Portfolios** folder. Open a standalone database outside that folder to link
it. To move from a direct-download build, first export a database backup from
that build, then select the saved file in the Mac App Store build.

## Switch or reopen a portfolio on iPhone

At launch, Cockpit reopens the most recently opened portfolio, including a
linked file. If it cannot open the file, it shows the portfolio chooser so
you can locate it or choose another one. Use **More → Manage App → Switch
portfolio** to change or close a portfolio, locate a moved file, or remove a
recent entry. Closing keeps the chooser open for the current session.

## Open or restore a backup on iPhone

Choose **Open a backup** and use **Browse → Locations → iCloud Drive** or
**On My iPhone** in Files. If Files opens inside a folder, go back to the list
of locations. iCloud Drive must be enabled on the iPhone. Files downloads
the selected backup if needed, and Cockpit shows progress while it validates
and opens an independent local copy. The source backup remains unchanged. To replace the open portfolio, choose
**Restore current portfolio**, review the backup and confirm. Use
**Settings → History** to undo or redo the replacement.

## Import and export on iPhone

Under **More → Manage App → Import & Export**, choose an
import format. CSV supports custom column headers, separators and saved
transaction mapping presets. For a Flex file containing multiple statements, choose a separate
cash destination for each source account and currency before opening the
preview. For statements with multiple currencies, map the alternate cash
accounts as needed. Review the destinations, warnings and duplicate rows
before applying an import.

See [import formats and limits](import-formats.md) before preparing a file.

## Maintain quotes manually

Open the security editor. Under **Quote sources** on Mac or **Quote Source**
on iPhone, enable **Pause online quotes** and save. Cockpit skips online
historical and latest quote retrieval and ignores their freshness for that
security. You can still enter or import prices and use them for valuation.
Turn the setting off to use the configured providers again.

Cockpit preserves the setting in its portfolio database and through PP XML
export and reimport. The preference controls quote retrieval in Cockpit.

## Work with an open portfolio on iPhone

Use the search button to open a screen, security, account, securities account
or transaction by name, identifier or booking details. When values are hidden,
search excludes amounts and notes. Manage provider credentials under
**More → Manage App → Settings → Quotes & providers → Provider API keys**.

### Dashboards and performance

Open **More → Dashboards** to create a dashboard, configure its widgets and
preview changes. Columns keep their saved order and appear one below the
other on iPhone. Use a widget’s actions to move it within or between columns.
Saved chart profiles are part of the portfolio: choose an asset profile in a
dashboard widget or a return profile under **Performance**. Open **Chart
Profiles** to choose the chart type and edit its profiles. The preview reflects
changes to the series before you save. Use each series' menu to move or remove
it, and **Add Series** to find additional series or benchmarks. Select
**Cancel** to discard the draft.

Open the **Performance** tab to see the return chart with its period control,
followed by time-weighted return and IRR. The Overview remembers the last
reporting period. Use **Recalculate** in its report settings to recalculate
the report.

### Accounts, transactions, and investment plans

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

### Securities, watchlists, and quotes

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

## Upgrade from Vermögen on Mac

The Mac app from GitHub Releases uses the bundle identifier `de.johannes.cockpit`
and copies preferences from `de.johannes.vermoegen` once, preserving any existing
Cockpit preferences.
Existing installations continue using `~/Library/Application Support/Vermoegen/`
so database paths, recent portfolios and retrieval metadata remain intact. New
installations use `~/Library/Application Support/Cockpit/`. Keychain entries are
read from the previous services when no Cockpit entry exists; saving credentials
replaces the previous entry, and signing out removes both services.
