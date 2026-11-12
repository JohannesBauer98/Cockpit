# Portable feature state

BookingsState, ImportsState, PaymentsState and PlanningState are Swift package
targets consumed by the Mac and iPhone features. Target dependencies are listed
in Package.swift; the app-specific layouts stay in their respective app trees.

Market data refresh on both platforms adds historical quotes for missing
completed dates and preserves existing points. Regular refresh revisits
recent dates and catches up after an absence; a historical-only request asks
the source for older gaps too. Live quotes remain separate and can change
intraday. ECB refresh adds missing currency pairs and dates. Unlike the
reference PP merge, these refreshes do not revise a stored daily point.
