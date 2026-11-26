# Real estate on Mac

Open a Cockpit portfolio and use the workspace menu beside the brand to
switch to Combined overview, Securities & accounts, or Real estate.
The valuation date in the window toolbar applies to the combined figures
and to property reports.

## Holding values and cash flow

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
only. Reserve transfers, security deposits and owner contributions are
tracked outside the cash-flow total. Gross rental yield annualizes the
current contractual rent, including parking and excluding utility advances.

Set an end date on a lease when it ends. Link rent receipts and rent changes
to their lease to include them in monthly receivables. Confirm a new dated
loan balance when replacing a provisional estimate from movements.
Reopen the editor after a concurrent portfolio change.

## Excel and documents

The local Excel importer recognizes the LUMA9 workbook template. It
retains cached cell values from the worksheets with their original layout
addresses. It maps acquisition, unit size, mortgage terms, rent assumptions,
construction milestones, capital, tax parameters, scenarios and annual
figures into editable planned records. Compare conflicting projected loan
balances in the review sheet. Repeated imports of the same cells are blocked.
Confirm actual balances and book payments separately from the workbook.
Workbook formulas are evaluated by the spreadsheet application. Cockpit
reads the saved results and lets you edit planning records individually.

Document records currently reference local files. SQLite backups preserve
those references. Copy the referenced documents separately when moving
the archive to another computer. Save a native Cockpit backup for transfers
with real estate. PP XML does not model these records.

## Scope and verification

The design and workflow currently target Mac. The stored types and report
arithmetic are in PortfolioCore. The iPhone app has no real estate
workbench in this increment. Native files containing real estate require
a Cockpit build with the new document model.

Use the `estate-overview`, `estate-holdings`, `estate-financing` and
`estate-holdings-privacy` scenes to review the Mac workbench. The
`features.real-estate` view-check suite covers totals and SQLite reopening.
Portfolio Performance 0.90.0's `ClientSnapshot` values the monetary
portfolio through accounts and depots. The property extension is outside
that oracle's scope. The workbook's cached results are the reference for
the template mapping.

