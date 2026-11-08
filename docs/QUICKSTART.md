# Try Cockpit on macOS

Open the disk image and drag **Cockpit** into **Applications**. If you received an app ZIP, extract it and open `Cockpit.app`. The Apple Silicon build requires macOS 14 or later. The app is ad hoc signed. macOS may block the first launch of a downloaded build. If that happens, dismiss the alert and use **System Settings → Privacy & Security → Open Anyway** for Cockpit, then confirm the launch. On older macOS versions, Control-clicking the app and choosing **Open** may also work. See [Apple’s instructions](https://support.apple.com/en-us/102445).

On a new installation, an optional interactive guide explains the app using your own portfolio. With no file open, it shows empty views. You can create or open a file during the guide and continue with it. Use the real controls while the guide stays visible; changes apply to the open portfolio as usual. Skip or finish at any time, and use **Help → Replay Tour** to start it again.

## Open an example portfolio

1. Select **New Portfolio File …** and choose a fresh local SQLite file. You can keep the default folder or choose a dedicated test directory.
2. Choose **File → Import PP XML …** and select an unencrypted Portfolio Performance XML file. The app imports a copy into the active database and preserves the source XML.
3. Open **Overview** and **Transactions**. Select a report scope to see how the report changes. Open a transaction to inspect its values.
4. Use the **File** menu to save a separate backup or export the current portfolio as PP XML. Choose **Close Portfolio File** to return to the file picker.

For an isolated test session, run the following command from the directory containing the app.

```sh
open -n --env COCKPIT_DATA_DIR="$PWD/Cockpit-Test-Data" "$PWD/Cockpit.app"
```

## Check the data status

The small status button to the left of Search and the privacy toggle shows whether the market data used at the selected valuation date is current. Green requires quotes for held securities and the exchange rates needed for holdings and nonzero cash balances. Historical dates use their trading calendar; today's valuation requires the last completed trading day. Missing or older data and failed retrievals show an amber status. Empty portfolios have a neutral status.

Click the status to inspect quote and exchange-rate dates and refresh market data. The details distinguish the last completed request, last successful retrieval, and last download that changed saved data. These times describe the latest requested update, which can cover a selection of securities. Activity is remembered locally per database; older or imported files show **Not recorded** until an update has been made. Manual transaction imports do not establish completeness.
## Keep quotes current

Opening a portfolio database automatically fetches historical and latest quotes for active securities with configured online sources. The app catches up from older saved quotes and revisits the last four weeks to fill recent gaps.

No action is needed when the stored data is recent, even if the provider returns no new quotes over a weekend. Friday quotes remain current through Monday. A notice appears above the current page when a security has no usable quote, its newest quote is more than three calendar days old, or the update reports a problem. Expand the notice for details, then choose **Review quote sources** or **Retry quote update**. Securities with manual sources may need quotes entered by hand. Inactive securities do not trigger this notice.

## Review a statement before importing

Choose **Import & Export** and open the transaction import form. Select a text-based statement PDF and assign the destination account and securities portfolio where required. Inspect the preview and compare dates, amounts, currencies, fees, taxes, and any matched transactions against the document before applying it. Potential duplicates are initially deselected. A failed file shows its error in the preview and can be excluded from a batch.

The matching source archive includes `docs/IMPORT_GAPS.md` with the supported format variants.
