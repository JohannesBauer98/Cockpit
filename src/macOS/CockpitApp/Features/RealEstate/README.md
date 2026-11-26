# Real estate on Mac

Open a Cockpit portfolio and use the workspace menu beside the brand to
switch to Combined overview, Securities & accounts, or Real estate.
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
its recorded date. A planned or archived property is excluded from holdings.

Use the property journal for rent, costs, settlements, repayments and related
payments. Link an existing account transaction to a property payment when
the date, currency, direction and amount agree. The link does not create
another account transaction. Unlinked payments track property cash flow
only. Loan drawdowns have their own financing series and a column in the
cash-flow analysis by property. Operating cash flow includes
repayments and interest and excludes financing proceeds, reserve transfers,
security deposits and owner contributions. Gross rental yield annualizes the
current contractual rent, including parking and excluding utility advances.

Set an end date on a lease when it ends. Link rent receipts and rent changes
to their lease to include them in monthly receivables. Confirm a new dated
loan balance when replacing a provisional estimate from movements.
Reopen the editor after a concurrent portfolio change.

The financing report includes actual construction-period and commitment
interest in the monthly interest total. In native planning, the loan
agreements panel also shows interest linked to each loan through the report
date. Both totals apply the ownership share and use the portfolio currency.

The financing header shows confirmed commitments, confirmed debt and unused
credit as of the report date. Unused credit is based on recorded confirmed
draws. Principal repayments do not restore it. If a statement shows a higher
balance than the draw history accounts for, the unused credit stays open.
Confirmed loan lines remain visible when the overall debt is incomplete.
The balance panel names the affected loans and opens the statement editor
for each one. A confirmed zero balance completes the total for an undrawn loan.

The start date controls when a confirmed lease or unit becomes active.
Upcoming records show the effective start date and are available through
the status filter. Draft units and leases use the planned status.

Use the section filters to choose a property, type and reporting period.
The property journal and its payment chart share their filters. Chart totals
apply ownership shares and convert entries into the portfolio currency.
Rows in the journal retain the original transaction amounts. Click a
rent or loan row to open its editor. The row menu offers a rent change,
move-out, balance confirmation or instalment where applicable. Add a move-out
from the lease to keep the end date and optional vacancy in one undo step.

The combined view shows gross assets, confirmed mortgage debt, property
equity and net worth at the same reporting date. Switch the wealth trend
between net worth and the underlying financial-asset and property-equity
series. A missing quote, valuation or balance leaves the corresponding
total or historical interval open. The allocation uses gross asset values
and can use the portfolio's existing classifications for securities and
accounts. With one classification it opens selected. Expand categories to
see their subgroups. Unassigned positions have a separate remainder.
Use **Valuation gaps** to open the affected property valuation, loan,
security or currency workflow at the indicated date. The panel includes
the current snapshot and the latest historical gap in the selected period.
Planned properties are counted separately. The property holdings page shows historical values and a
financing breakdown alongside the property directory. Move the pointer
over a chart to see its values and click to pin a date.

## Native planning and Excel migration

In **Construction phase**, use **Confirm disbursement** on an existing
scheduled drawdown. Review the amount and the actual disbursement date
before saving. A confirmed advance can be recorded against a loan whose
remaining commitment is still planned. The monthly chart separates planned
purchase payments, forecast draws and confirmed draws. Link a draw to its
construction milestone to reduce the projected funding for that installment.
An optional account link uses the lender's incoming disbursement.
Confirmed construction and commitment interest can also reference the
planned loan and appear in the corresponding paid-interest totals.

Open **Planning** and select a property. **Planning inputs** links to the
acquisition sheet, rent and costs, loan agreements, construction milestones,
starting equity, and tax assumptions. The acquisition sheet sums the unit
and parking prices, itemized closing costs, and committed capital. Acquisition,
rental, equity, tax, scenario and financing editors preview calculation inputs
and results side by side. Construction dates and installment shares can be
updated together in the payment schedule.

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
the forecast. Reopen the reporting period to adjust or review it.
Statement balances and later confirmed principal movements determine actual
debt. The report links recorded variance categories to the property journal.

The tax worksheet shows configurable building, parking and optional
special depreciation. Confirm the basis, method, rates and payment month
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
construction and capital inputs into native records. **Workbook
reconciliation** lists the mapped worksheets and compares Cockpit's calculated
balance with both archived workbook amounts and the referenced financing
year. The archived values and choices do not drive the native calculation.
An older import can use its archived inputs to populate newly available
fields. Explicitly edited aggregate amounts and existing confirmed records
are retained.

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
the archive to another computer. Save a native Cockpit backup for transfers
with real estate. PP XML does not model these records.

## Scope and verification

The design and workflow currently target Mac. The stored types and report
arithmetic are in PortfolioCore. The iPhone app has no real estate
workbench in this increment. Native files containing real estate require
a Cockpit build with the new document model.

Use the `estate-*` scenes to review the Mac pages, property detail, privacy
state, rent editor, workbook update sheet and plan comparison. The
`features.real-estate` view-check suite covers cash-flow aggregation, rent
linking, totals, SQLite reopening, workbook reconciliation and the
comparison basis. The workbook's cached values and the synthetic examples
are the reference for the property extension. Portfolio Performance
0.90.0's [ClientSnapshot](https://github.com/portfolio-performance/portfolio/blob/789cbb149c2d891d9c353dbac467a15f91e5890b/name.abuchen.portfolio/src/name/abuchen/portfolio/snapshot/ClientSnapshot.java)
values the monetary portfolio through accounts and depots.

