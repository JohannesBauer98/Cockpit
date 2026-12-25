# Get started with Cockpit Portfolio on Mac

## Install Cockpit

On an Apple silicon Mac with macOS 14 or later, check [Cockpit for Mac](https://www.cockpit-portfolio.johannes-bauer.dev/en/download#mac) for availability. Once Apple publishes the app, use the Store link there to install **Cockpit Portfolio**. Open it from the Store or from **Applications** in Finder.

## Create or open a portfolio

- To create a portfolio, choose **New Portfolio File …**, enter a name, and choose **Create**. Cockpit saves the SQLite database in its **Portfolios** folder.
- To open an existing Cockpit database, choose **Open File …** in the portfolio chooser and select the `.sqlite` file. With a portfolio open, use **File → Open Portfolio File …**.

On a new installation, an optional interactive tour explains the app using your open portfolio. You can create or open a portfolio during the tour. To replay it later, choose **Help → Replay Tour**.

On launch, Cockpit Portfolio reopens the last available portfolio on **Combined overview**. If the recent file is unavailable, use the portfolio chooser. From the sidebar, open **Securities & accounts** or **Real estate**. The workspace menu beside the brand includes all three destinations. Use **Settings** or **Customize Sidebar** at the bottom of each sidebar. Layouts are saved per workspace.

## Move a portfolio from an earlier direct download

1. In the earlier app, open your portfolio and choose **File → Back Up Database …**. Save the backup in **Documents** or another folder you can access from Finder.
2. Open the backup in the App Store version with **File → Open Portfolio File …**. Cockpit links to the selected file and saves changes back to it. Keep a separate backup copy for recovery.

## Try the example or import Portfolio Performance XML

1. Save the [example XML](https://raw.githubusercontent.com/JohannesBauer98/Cockpit/main/src/reference/fixtures/synthetic.xml) or an unencrypted export from Portfolio Performance, then create a new Cockpit portfolio for the import.
2. Choose **File → Import → Import PP XML …** and select the XML file. The original XML stays separate from the Cockpit database.
3. Switch to **Securities & accounts** and open **Overview** or **Transactions**. Select a report scope or open a transaction to inspect its values.
4. Choose **File → Back Up Database …** to save a standalone SQLite copy, or **File → Export PP XML …** to export for Portfolio Performance.

## Use the same file on Mac and iPhone

Use **File → Back Up Database …** to save a standalone SQLite file in iCloud
Drive, then open that file in Cockpit on Mac. On iPhone, choose **Open linked
portfolio** and select the same file in Files. Edit on one device at a time.
The Mac status bar shows when a change has been saved to the selected file.
Let iCloud finish syncing before opening it on the other device. See the [file and recovery
instructions](https://github.com/JohannesBauer98/Cockpit/blob/main/docs/guides/portfolios.md#open-a-copy-or-link-a-portfolio)
for how to handle a save conflict.

## Check the data status

The small status button to the left of Search and the privacy toggle shows whether the market data used at the selected valuation date is current. Green requires quotes for held securities and the exchange rates needed for holdings and nonzero cash balances. Historical dates use their trading calendar; today's valuation requires the last completed trading day. Missing or older data and failed retrievals show an amber status. Empty portfolios have a neutral status.

Click the status to inspect quote and exchange-rate dates and refresh market data. The details distinguish the last completed request, last successful retrieval, and last download that changed saved data. These times describe the latest requested update, which can cover a selection of securities. Activity is remembered locally per database; older or imported files show **Not recorded** until an update has been made. Manual transaction imports do not establish completeness.

## Keep quotes current

Opening a portfolio database automatically fetches historical and latest quotes for active securities with configured online sources. The app catches up from older saved quotes and revisits the last four weeks to fill recent gaps.

No action is needed when the stored data is recent, even if the provider returns no new quotes over a weekend. Friday quotes remain current through Monday. A notice appears above the current page when a security has no usable quote, its newest quote is more than three calendar days old, or the update reports a problem. Expand the notice for details, then choose **Review quote sources** or **Retry quote update**. Securities with manual sources may need quotes entered by hand. Inactive securities do not trigger this notice.

## Find and record transactions

In **Transactions**, open **Accounts & Portfolios** to search by name and choose an account, portfolio, or account group. The category tabs separate similarly named accounts and portfolios. The journal search, transaction type, and period filters apply together. Select **All accounts & portfolios** to clear the scope filter.

Choose **Record Transaction** and select the scope and transaction type. For a purchase or sale, enter the security, portfolio, reference account, date, shares, and price. **Calculate from price** shows gross value, charges, and the total account debit or credit. A price suggestion uses the most recent available quote on or before the booking date and shows its actual date. Confirm the execution price against your statement.

For different security and account currencies, enter the statement's exchange rate in the displayed direction. To enter an exact statement settlement amount instead, turn off **Calculate from price**; supply the foreign gross and rate where required. Existing transactions start in statement-amount mode so opening the editor does not recalculate their saved amounts. Imported charge details that cannot be edited safely remain preserved.

Correct the displayed validation messages before saving. **Save & New** saves one transaction and clears the amounts, shares, charges, and note for another entry while keeping the selected context. When financial values are hidden, the editor hides its inputs and disables saving.

## Review a statement before importing

Choose **Import & Export** and open the transaction import form. Select a text-based statement PDF and assign the destination account and securities portfolio where required. Inspect the preview and compare dates, amounts, currencies, fees, taxes, and any matched transactions against the document before applying it. Potential duplicates are initially deselected. A failed file shows its error in the preview and can be excluded from a batch.

See [import coverage and boundaries](https://github.com/JohannesBauer98/Cockpit/blob/main/docs/guides/import-formats.md)
in the repository for supported format variants.
