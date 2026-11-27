# Real estate on Mac

Open a Cockpit portfolio to start on Combined overview. Use its sidebar or
the workspace menu beside the brand to open Real estate. Settings and
Customize Sidebar are in the footer. Changes to the Real estate layout are
saved separately from the other workspaces.
The valuation date in the window toolbar applies to the combined figures
and to property reports.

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
The cash-flow page shows reserve movements beside operating cash flow.
Select a chart period to open its payments. Use **Export annual cash flow**
to export the active report interval in portfolio currency.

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
The history and the selected property's annual projection appear side by side
on wide windows. Below them, full-width contract rows show the draw share
when supported by the records and open to reveal the terms and loan actions.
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
The rental receivables report prorates contracted rent for partial months
and dates rent changes within the month.
The property journal and its payment chart share their filters. Chart totals
apply ownership shares and convert entries into the portfolio currency.
Rows in the journal retain the original transaction amounts. Click a
rent or loan row to open its editor. The row menu offers a rent change,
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

The allocation shows a solid pie with amounts and percentage shares in
the table below. Hover over or select a slice or its row to highlight both.
Shares use positive asset values. Zero balances appear in the table, and
negative balances remain in gross assets.
Use the existing portfolio classifications for securities and accounts.
A single classification opens selected. Each top-level category includes
its subcategories, and you can expand the row to see their amounts.
Unassigned positions have a separate remainder.
Use **Valuation gaps** to open the affected property valuation, loan,
security or currency workflow at the indicated date. The panel includes
the current snapshot and the latest historical gap in the selected period.
Planned properties are counted separately. The property holdings page shows historical values and a
financing breakdown alongside the property directory. Move the pointer
over a chart to see its values and click to pin a date.

## Native planning and Excel migration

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

**Construction funding by month** opens on the chart. Switch to **Table**
to see the monthly figures in the same panel. Both views keep the selected
month and share the monthly details and recorded payments menu.
The full-width cumulative drawdowns chart compares planned and confirmed
amounts with the recorded purchase price. Its dashed reference line uses
the purchase price from the acquisition record, before closing costs.
Construction interest appears in the panel below it.

Creating a property opens **Planning → Inputs** on the acquisition form.
Choose any of the six setup steps in the rail or the compact step picker.
Edit the contract, monthly rent, loans, tax assumptions, equity payments and
construction installments beside their live summaries. Choose a loan by name,
add subsequent equity payments, or edit several milestones together.
**Apply and continue** saves the selected section in one portfolio revision.
Changing setup steps keeps pending edits in memory. **Reset** reloads the
selected section from the portfolio. Save before leaving Planning inputs.
Unreviewed tax assumptions and incomplete schedules can be saved as work
in progress. Combined installments above the purchase price require a correction.
A confirmed debt-free property without loans and an existing property without
a construction phase exclude those steps from the progress total.

Cockpit derives month-end debt and cash flow from dated draws, loan terms,
payments, rent and operating assumptions. Choose a milestone, linear,
or completion draw schedule. The loan report shows scheduled balances per
contract and offers a dated refinancing entry. At the fixed-rate boundary,
the base model leaves debt and dependent cash flow open until new terms or
a payoff is available. Illustrative refinancing rates and alternative draw
schedules can be tried in Planning without saving them. Forecast also
shows operating cash after repayment and reserves, distinct from the
purchase and financing flows used for capital requirements. Open an annual
row to select its calculation. Hover over or move across the chart with the
arrow keys to inspect dates. Click the chart to fix the selection across the
cards, calculation and table. Use the legend to toggle the value, debt and
equity series. Open monthly values to inspect payments and compare cash flow
before and after estimated taxes in the property's currency.

**Plan and actual** compares complete calendar months on the same
before-tax basis. Approving a plan takes a snapshot of the monthly figures.
Previous approvals remain selectable. Until closure, posted amounts are
provisional. After closure, recorded cash flow replaces those months in
the forecast. Review open rents and empty months before closing. Broken
payment links must be repaired first. Reopen the reporting period to adjust or review it.
Statement balances and later confirmed principal movements determine actual
debt. The report links recorded variance categories to the property journal.

Open **Planning → Annual cash flow** on any property. The overview shows
cash before tax and after estimated tax, including principal and reserves.
Its year selection also drives the calculation panel and monthly detail.
**Annual statement** shows the model from its first year through the full
year of the last projected payoff. When the financing terms leave that
date open, it shows the standard forecast horizon. Scroll horizontally
or pick a year to bring its column into view. The statement includes rent
and vacancy, operating costs and recoveries, debt service by contract,
depreciation, tax effects and closing balances. It uses the whole
property in its own currency. The monthly average divides the annual
amount by 12. A gap in a year leaves the cumulative value open.

The default after-tax series places each estimate in the projected
payment year. **Tax year** attributes the estimate to the year it
relates to. The tax calculation shows the two dates together.
**Recorded payments** shows all years from the first recorded activity
through the reporting date, capped at the current day. Explicit tax payments and
refunds support both payment-year and tax-year views. Closed months also
inform the forecast. Both views work
from Cockpit records, including on properties without an imported workbook.

The tax worksheet reads the four LUMA9 choices from `Eingaben!C79` and
shows the active method over the 30 full model years in `Abschreibungsplan`.
Regular building depreciation uses the original building share for the linear
method and the balance after prior regular deductions for the declining method.
Parking has its own 2% annual deduction. The two combined methods add 5% of
the capped dwelling basis in model years one through four. Show the template's
cost-limit warning even when its formula includes the supplement in the total.
Previously configured custom rates remain editable. The monthly forecast
starts on the entered date, prorates partial periods and limits deductions to
the remaining asset basis. Confirm the basis, method, rates and payment month
before including estimated tax cash flow. Depreciation affects modeled
taxable income. Use the deductible amount and the document reference on
actual expenses for the tax review. The capital view includes an optional
target cash buffer and applies dated equity contributions in the month they
are due. The scenario comparison shows cash, equity, sale costs and debt in
two saved variants through each modeled sale month. After-tax scenario
results include only operating tax payments. The sample tax and refinancing
inputs are temporary previews.
Enter sale costs, including explicit zero if applicable. Estimated proceeds,
gain and IRR depend on a complete balance and liquidity projection.
MIRR also requires the financing and reinvestment rates.

The importer recognizes the LUMA9 Excel template. It archives cached cell
values with their worksheet addresses and maps the acquisition, loan, rental,
construction and capital inputs into native records. The import review
retains the original worksheet data for review. Planning screens use
Cockpit records. For an older import, use **Save migrated planning inputs**
to persist recovered fields alongside the current values and existing
confirmed records.

The source preview includes future columns in sheets marked `-Ist`. Use
**Record a payment from Excel** to record a reviewed payment with its source
cell, date and type. Identical payments and reused cells are flagged.
**Update from Excel** previews changes to mapped records, keeps their stable
IDs and preserves confirmed records and unrelated plans. Confirm the
destination if the workbook identity differs.

The PP interchange has no comparable native real-estate calculation. Compare
the model to independent dated payment schedules and use the archived
workbook as migration evidence. Local LUMA9 source data and results belong
in `.local/`.

From a planned property, **Add to property holdings** captures acquisition,
actual handover, market value, statement balances and selected units in
one save. An optional lease uses the rent assumptions and the selected
unit. The preview shows the property's contribution to debt and net worth
at handover, in the reporting currency. Use **Edit → Undo Last Change**
to revert the complete transition.

Document records currently reference local files. SQLite backups preserve
those references. Copy the referenced documents separately when moving
the archive to another computer, then use **Relink file** for broken links.
Save a native Cockpit backup for transfers
with real estate. PP XML does not model these records.

## Scope and verification

The design and workflow currently target Mac. The stored types and report
arithmetic are in PortfolioCore. The iPhone app has no real estate
workbench in this increment. Native files containing real estate require
a Cockpit build with the new document model.

Use the `estate-*` scenes to review the Mac pages, property detail, privacy
state, rent editor, workbook update sheet and plan comparison.
`estate-overview-classification` shows the net worth area chart and the pie
with assigned, unassigned and zero values. The stock row includes a nested
classification.
`estate-overview-components` shows both aligned plots with a confirmed draw.
`estate-sidebar-editing`, `estate-sidebar-settings`, and
`estate-overview-sidebar-editing` show the shared sidebar controls.
`estate-overview-dark` shows the pie and table in a narrower Dark Mode window.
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
`estate-holdings-loading-dark` and
`estate-holdings-loading-privacy` show the loading layout in Dark Mode
and with financial values hidden. The `estate-plan-annual*` scenes use
synthetic native records for the overview, annual statement, confirmed
payments, an open estimate, loading, Dark Mode and privacy. The
`features.real-estate` view-check suite covers cash-flow aggregation, rent
linking, totals, SQLite reopening, workbook reconciliation and the
comparison basis. The workbook's cached values and the synthetic examples
are the reference for the property extension. Portfolio Performance
0.90.0's [ClientSnapshot](https://github.com/portfolio-performance/portfolio/blob/789cbb149c2d891d9c353dbac467a15f91e5890b/name.abuchen.portfolio/src/name/abuchen/portfolio/snapshot/ClientSnapshot.java)
values the monetary portfolio through accounts and depots.

