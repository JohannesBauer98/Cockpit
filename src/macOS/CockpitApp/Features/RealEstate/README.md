# Real estate on Mac

Open a Cockpit portfolio to start on Combined overview. Use its sidebar or
the workspace menu beside the brand to open Real estate. Settings and
Customize Sidebar are in the footer. Changes to the Real estate layout are
saved separately from the other workspaces.
The valuation date in the window toolbar applies to the combined figures
and to property reports. The Valuations search bar includes a property
selector. Other reports show the active property under the page title.
Use **Reset filters** to return those reports to all properties. Click a
property name in the directory to open its details.

## Holding values and cash flow

The directory, property details and charts load their calculations in the
background. Returning to a recent view reuses its results for the same
document revision, property and period. Editing the portfolio invalidates
those results. Changing the holdings history period does not reload the
directory. Instruments can time the independent work in the Cockpit
**Real Estate Reports** signpost category.

Enter an estimated or appraised whole-property value. On an owned property,
confirm that it is debt-free or enter each actual loan and its latest
statement balance. Movements after the balance date update outstanding
principal. Enter the ownership percentage separately. The combined report
applies that percentage and converts property values and balances to the
portfolio currency at the selected date. A missing market value, loan
balance or FX rate leaves the affected total open. A sale takes effect on
its recorded date. Activation with a handover date starts holdings on that
date. New archives retain the holding up to the date of archiving.

Use the property journal for rent, costs, settlements, repayments and related
payments. Link an existing account transaction to a property payment when
the date, currency, direction and amount agree. The link does not create
another account transaction. Unlinked payments track property cash flow
only. Loan drawdowns have their own financing series and a column in the
cash-flow analysis by property. Operating cash flow includes
repayments and interest and excludes financing proceeds, reserve transfers,
security deposits and owner contributions. Gross rental yield annualizes the
current contractual rent, including parking and excluding utility advances.
The cash-flow page shows operating cash flow after interest and principal,
including recorded construction interest. Select a chart period to update
the totals and the breakdown by property. **Cash flow bookings** opens the
matching operating records with the same property, dates, and search.
**All bookings** also shows other transactions in that period, such as
purchase installments and drawdowns. In the property journal, **Record
Transaction** opens one sheet with the booking type, property and the
fields for that type. Use **Assign** to repair an outdated link, or open
**Edit** to assign an existing transaction to a journal-only payment.
Record tax payments and refunds in the property journal by payment date and
tax year.

Set an end date on a lease when it ends. Link rent receipts and rent changes
to their lease to include them in monthly receivables. Track new loans from the
first disbursement to start at zero and build the balance from recorded draws
and principal repayments. A dated statement acts as the opening balance for
an existing loan or replaces the balance on that date for reconciliation.
Reopen the editor after a concurrent portfolio change.

The financing report includes actual construction-period and commitment
interest in the monthly interest total. The loan agreements panel shows
interest linked to each loan through the report date. Both totals apply the
ownership share and use the portfolio currency.

The financing header shows confirmed commitments, confirmed debt and unused
credit as of the report date. Unused credit is based on recorded confirmed
draws. Principal repayments do not restore it. If a statement shows a higher
balance than the draw history accounts for, the unused credit stays open.
Confirmed loan lines remain visible when the overall debt is incomplete.
Select a contract to see its terms, credit line, and loan actions below the
table. Expand the debt history and payments section for historical figures
and the selected property's loan projection.
The balance panel names the affected loans and opens the statement editor
for each one. An undrawn loan tracked from the start contributes zero debt.
A recorded draw can establish a movement-based balance before the first
statement. Handover uses the balance available for its date and asks for a
statement amount when that balance cannot be determined. The combined overview
shows known construction debt before handover alongside the holdings totals.

The start date controls when a confirmed lease or unit becomes active.
Upcoming records show the effective start date and are available through
the status filter. Draft units and leases use the planned status.

Use the section filters to choose a property, type and reporting period.
Use **Rent payments** for the month's receivables and click a row to see the
rent components. Open a paid row's receipts or record a missing payment
from its action. Use **Leases** to manage contracts and related records.
Monthly receivables prorate rent for partial months and apply rent changes
within the month.
The property journal payment summary follows the visible rows and shows
operating income, expenses and the balance at the ownership share in the
portfolio currency. Journal rows show the original transaction amounts.
Use **Open cash flow** for the history. Click a rent or loan row to open
its editor. The row menu offers a rent change,
move-out, balance confirmation or instalment where applicable. Add a move-out
from the lease to keep the end date and optional vacancy in one undo step.

The combined view shows gross assets, confirmed mortgage debt, property
equity and net worth at the same reporting date. The net worth area chart
marks changes on confirmed construction debt dates. Switch to **By asset
type** to see securities and accounts above the property contribution,
including construction debt. Both plots share the date axis and show their
own currency scales. Hover, click or use the arrow keys to inspect the same
date in both plots. A missing quote, valuation or balance leaves the
corresponding total or historical interval open.

The allocation uses the same green ring as the classification distribution.
The total appears in the center, with amounts and percentage shares in
the legend beside it. At narrower widths the legend moves below the ring.
Hover over or select a slice or its row to highlight both.
Shares use positive asset values. Zero balances appear in the legend,
and negative balances remain in gross assets.
Use the existing portfolio classifications for securities and accounts.
A single classification opens selected. Each top-level category includes
its subcategories, and you can expand the row to see their amounts.
Unassigned positions have a separate remainder.
Use **Valuation gaps** to open the affected property valuation, loan,
security or currency workflow at the indicated date. The panel includes
the current snapshot and the latest historical gap in the selected period.
The property directory groups holdings and construction separately. Use
the directory to compare market values, valuation dates, outstanding debt,
equity, and current-month cash flow. Open an individual property to see its
value history and the management pages for that property.

## Construction phase and Excel import

In **Construction phase**, expand a milestone and choose **Record payment**.
Enter the actual payment date and amount, then choose own funds, a direct
bank payment, or an available recorded drawdown. A direct payment saves the
purchase payment and associated draw in one undo step. Enter the portion
paid by the bank when the rest came from own funds. Linking a recorded
draw attributes funds to the milestone and preserves the recorded principal
movement. The preview shows the resulting open installment, loan balance,
and unused credit.

Use **Confirm disbursement** for an advance received separately from
the purchase payment. Link it to the milestone to reduce projected funding
for that installment. Older payments without an explicit allocation reserve
funds against draws already attributed to the same milestone. For corrections,
edit the recorded purchase payment or draw. Release the allocation from the
purchase payment before changing its underlying draw in ways that affect
the allocation. An optional account link can be added on the corresponding
record. Confirmed advances and construction interest can also reference
planned loans.

Select a milestone to see its remaining invoice amount and attributed
drawdowns. Expand **Drawdowns and construction interest** for the monthly
funding view. **Construction funding by month** opens on the chart. Switch to **Table**
to see the monthly figures in the same panel. Both views keep the selected
month and share the monthly details and recorded payments menu.
The full-width cumulative drawdowns chart compares planned and confirmed
amounts with the recorded purchase price. Its dashed reference line uses
the purchase price from the acquisition record, before closing costs.
Construction interest appears in the panel below it.

Creating a property opens its details in **Property holdings**. Use
**Acquisition** there to record the price and closing costs. Manage leases
under **Rental management**, contracts under **Property financing**, and
installments under **Construction phase**.

The importer recognizes the LUMA9 Excel template. It archives cached cell
values with their worksheet addresses and maps acquisition, units, loan
terms, and installments into property records. The importer reads the
same cells for these records as the previous version. Existing imported
acquisitions and loans can still recover their terms from the stored
worksheets.

The source preview includes future columns in sheets marked `-Ist`. Use
**Record a payment from Excel** to record a reviewed payment with its source
cell, date and type. Identical payments and reused cells are flagged.
**Update from Excel** previews changes to mapped records, keeps their stable
IDs and preserves confirmed records and earlier planning data. Confirm the
destination if the workbook identity differs.

The PP interchange has no comparable native real-estate calculation. Compare
the model to independent dated payment schedules and use the archived
workbook as migration evidence. Local LUMA9 source data and results belong
in `.local/`.

From a planned property, **Add to property holdings** captures acquisition,
actual handover, market value, statement balances and selected units in
one save. Enter the rent for an optional lease and choose its unit. The preview shows the property's contribution to debt and net worth
at handover, in the reporting currency. Use **Edit → Undo Last Change**
to revert the complete transition.

Portfolios saved by earlier versions retain their previous planning records,
snapshots, and document references when saved or backed up. Use a native
Cockpit backup when moving a portfolio with real estate because PP XML
cannot represent these records.

## Scope and verification

The design and workflow currently target Mac. The stored types and report
arithmetic are in PortfolioCore. The iPhone app has no real estate
workbench in this increment. Native files containing real estate require
a Cockpit build with the new document model.

Use the `estate-*` scenes to review the Mac pages, property detail, privacy
state, rent editor, and workbook update sheet.
The `estate-design-*` scenes show each workspace page with the same three
synthetic properties, including the separate maintenance view.
`estate-design-units` shows mixed occupancy and a planned unit.
`estate-design-unit-add` and `estate-design-unit-editor` show the same sheet
with property selection for creation and derived occupancy for an active lease.
`estate-design-maintenance` includes overdue, upcoming and completed work.
`estate-design-loans-scoped` shows credit utilization in the contract table
with its search and property scope reset. The `estate-design-loans-history`
and `estate-design-loans-activity` scenes show the other contract tabs.
The `-add`, `-payment`, and `-payoff` loan scenes show the same booking
sheet with its record type selector and the applicable amount preview.
`estate-design-cash-flow` shows the cash-flow history and period summary.
`estate-design-cash-flow-bookings` shows the period's journal tab.
`estate-design-cash-flow-editor` shows the result preview for a payment.
`estate-design-journal` shows the filtered summary and the link states.
`estate-design-journal-editor` and `estate-design-journal-assignment`
cover construction interest entry and an outdated drawdown assignment.
`estate-overview-classification` shows the net worth area chart and the
allocation ring with assigned, unassigned and zero values. The stock row
includes a nested classification.
`estate-overview-components` shows both aligned plots with a confirmed draw.
`estate-sidebar-editing`, `estate-sidebar-settings`, and
`estate-overview-sidebar-editing` show the shared sidebar controls.
`estate-overview-dark` shows the ring and legend in a narrower Dark Mode window.
`estate-financing-movements` shows an undrawn loan and a partially drawn loan
with balances calculated from recorded movements.
`estate-*-loading` scenes hold chart and table placeholders in place for
inspection. `estate-construction-partial` pairs a pending financing projection
with confirmed drawdowns. `estate-construction-installments` and its Dark Mode
and privacy variants show a funded milestone with its purchase payment still
open. `estate-construction-installments-partial` shows the teal progress bar
with a partially drawn installment and the remaining amount.
`estate-construction-funding` shows the monthly chart, and
`estate-construction-funding-table` shows the same panel with the table selected.
Both include linked payments, the cumulative chart with its purchase-price
line, and construction interest. Use `estate-construction-funding-dark` for
the dark appearance and the privacy variants for masked values.
`estate-installment-payment` previews the direct bank payment workflow
and the resulting installment and loan values.
`estate-design-valuations` shows the matching summary card surfaces and the
history's Edit action. Its `-privacy` variant masks values and disables edits.
`estate-design-valuation-detail` shows the prefilled valuation editor that
opens from the history. The form and its inline removal confirmation use
the Mac booking sheet.
`estate-holdings-loading-dark` and
`estate-holdings-loading-privacy` show the loading layout in Dark Mode
and with financial values hidden. The `features.real-estate` view-check
suite covers cash-flow aggregation, rent linking, loan terms, construction
payments, workbook updates, and reopening portfolios with archived records. The workbook's cached values and the synthetic examples
are the reference for the property extension. Portfolio Performance
0.90.0's [ClientSnapshot](https://github.com/portfolio-performance/portfolio/blob/789cbb149c2d891d9c353dbac467a15f91e5890b/name.abuchen.portfolio/src/name/abuchen/portfolio/snapshot/ClientSnapshot.java)
values the monetary portfolio through accounts and depots.

