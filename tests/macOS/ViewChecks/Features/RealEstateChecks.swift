import Foundation
import AppContracts
@testable import FeatureRealEstate
import PortfolioCore
import PortfolioIO
import PortfolioPersistence

struct RealEstateChecks: ViewCheckSuite {
  static let name = "features.real-estate"

  @MainActor static func run() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("real-estate.sqlite")
    let store = try PortfolioStore.createNew(url)
    var document = PortfolioDocument()
    RealEstateExample.add(to: &document)
    let day = "2026-10-31"
    let totals = RealEstateSummary(document: document, at: day, from: "2026-10-01")
    guard totals.value == 550_000, totals.debt == 158_400,
      totals.equity == 391_600, totals.cashFlow == 650
    else { throw CheckFailure(description: "Expected property totals with plan data excluded") }

    let properties = document.realEstate ?? []
    let movements = properties.flatMap { property in
      property.entries.map { RealEstateMovement(entry: $0, property: property) }
    }
    let october = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 7)["2026-10"] ?? nil
    guard october?.income == 1_930, october?.expenses == 430, october?.interest == 430,
      october?.principal == 420, october?.net == 650
    else { throw CheckFailure(description: "Expected the October ledger and chart amounts to reconcile") }

    guard let owned = properties.first,
      let rent = RealEstateRentPosition.monthly("2026-10", through: day, property: owned, in: document).first,
      rent.scheduled == 1_100, rent.received == 1_100, rent.remaining == 0
    else { throw CheckFailure(description: "Expected receipts to be reconciled against their associated lease") }
    var broken = owned
    guard let index = broken.entries.firstIndex(where: { $0.kind == .rent })
    else { throw CheckFailure(description: "Missing rent receipt in example property") }
    broken.entries[index].transactionID = "missing"
    let incomplete = RealEstateRentPosition.monthly("2026-10", through: day, property: broken, in: document).first
    guard incomplete?.received == nil, incomplete?.remaining == nil else {
      throw CheckFailure(description: "A broken booking link must not turn into a zero receipt or open rent amount")
    }

    try validatePortfolioXMLMutation(document)
    try store.save(document, name: "Real estate")
    let read = try PortfolioStore.openExisting(url).snapshot().document
    guard read.realEstate == document.realEstate else {
      throw CheckFailure(description: "Expected properties and linked records after SQLite reopen")
    }
    if case .success = Result(catching: { try exportPortfolioXML(read) }) {
      throw CheckFailure(description: "PP XML export would silently drop real estate")
    }
    try checkWorkbookUpdate()
    try checkWorkspacePresentation()
    try checkWorkbookSourceAndMetadata()
    try checkCashFlowBasis()
    try checkEffectiveStatus()
    try checkCombinedWealth()
    try checkCombinedReportWithHistoricalFXGap()
    try checkActivationAndBackup(in: folder)
    try checkWorkbookActual()
    try checkOwnershipSaleAndClassification()
    try checkLoanProjectionAndLegacyRecords(in: folder)
    try checkReleaseRealEstateWorkflows(in: folder)
    try checkInstallmentPaymentFunding()
    try checkMixedPropertyPortfolio()
    try checkConfirmedConstructionDrawdown()
    try checkConstructionInterestOnPlannedLoan()
    try checkFinancingInterestTotals()
    try checkFinancingBalances()
    try checkHoldingsHistory()
    try await checkReportLoading()
    try checkEditorValidation()
    try checkJournalPaymentRegressions()
    try checkOccupancyAndValuationBoundaries()
    try checkCombinedDebtEventBoundaries()
    try checkWorkbookBudgetBounds()
    if let workbook = ProcessInfo.processInfo.environment["COCKPIT_LUMA9_WORKBOOK"] {
      try checkLocalWorkbook(at: workbook, in: folder)
      count += 2
    }
    count += 114
  }

  private static func checkWorkbookBudgetBounds() throws {
    var expansion = WorkbookBudget()
    try expansion.consumeExpandedBytes(8_000_000)
    try expansion.consumeExpandedBytes(8_000_000)
    try expansion.consumeExpandedBytes(8_000_000)
    guard (try? expansion.consumeExpandedBytes(1)) == nil else {
      throw CheckFailure(description: "Reject aggregate workbook expansion beyond the shared byte budget")
    }

    var metadata = WorkbookBudget()
    guard (try? metadata.consumeMetadata(WorkbookBudget.maximumMetadataRecords + 1)) == nil else {
      throw CheckFailure(description: "Reject excessive workbook relationship metadata")
    }
    var strings = WorkbookBudget()
    guard (try? strings.consumeSharedStrings(WorkbookBudget.maximumSharedStrings + 1)) == nil else {
      throw CheckFailure(description: "Reject excessive shared-string objects")
    }
    var sheets = WorkbookBudget()
    guard (try? sheets.consumeSheets(WorkbookBudget.maximumSheets + 1)) == nil else {
      throw CheckFailure(description: "Reject excessive worksheet objects")
    }
    var rows = WorkbookBudget()
    for _ in 0..<5 { try rows.consumeRows(20_000) }
    guard (try? rows.consumeRows(1)) == nil else {
      throw CheckFailure(description: "Reject excessive aggregate worksheet rows")
    }
    var cells = WorkbookBudget()
    try cells.consumeCells(150_000)
    try cells.consumeCells(150_000)
    guard (try? cells.consumeCells(1)) == nil else {
      throw CheckFailure(description: "Reject excessive aggregate worksheet cells")
    }
    var text = WorkbookBudget()
    try text.consumeRetainedTextBytes(8_000_000)
    try text.consumeRetainedTextBytes(8_000_000)
    guard (try? text.consumeRetainedTextBytes(1)) == nil else {
      throw CheckFailure(description: "Reject excessive retained workbook text")
    }
    var objects = WorkbookBudget()
    try objects.consumeRows(WorkbookBudget.maximumRows)
    try objects.consumeCells(WorkbookBudget.maximumCells)
    guard (try? objects.consumeMetadata(1)) == nil else {
      throw CheckFailure(description: "Reject excessive aggregate workbook objects")
    }

    var supported = WorkbookBudget()
    try supported.consumeExpandedBytes(12_000_000)
    try supported.consumeMetadata(64)
    try supported.consumeSharedStrings(20_000)
    try supported.consumeSheets(13)
    try supported.consumeRows(25_000)
    try supported.consumeCells(200_000)
    try supported.consumeRetainedTextBytes(8_000_000)
  }

  private static func checkWorkspacePresentation() throws {
    let letUnit = RealEstateEntry(kind: .unit, name: "Let apartment", day: "2026-01-01")
    let vacant = RealEstateEntry(kind: .unit, name: "Vacant apartment", day: "2026-01-01", values: ["use": "vacant"])
    let future = RealEstateEntry(kind: .unit, name: "Future apartment", day: "2027-01-01")
    let lease = RealEstateEntry(kind: .lease, name: "Lease", day: "2026-02-01", relatedID: letUnit.id)
    let previous = RealEstateEntry(kind: .valuation, name: "Previous", day: "2026-08-01", values: ["amount": "400000"])
    let recent = RealEstateEntry(kind: .valuation, name: "Recent", day: "2026-11-18", values: ["amount": "420000"])
    let property = RealEstateProperty(name: "First property", entries: [letUnit, vacant, future, lease, previous, recent])
    let other = RealEstateProperty(name: "Other property", entries: [
      .init(kind: .valuation, name: "Other value", day: "2026-11-17", values: ["amount": "700000"])
    ])
    let day = "2026-11-27"
    let usage = EstateUnitUsage(property: property, units: [letUnit, vacant, future], at: day)
    guard usage.active == 2, usage.rented == 1, usage.vacant == 1, usage.planned == 1 else {
      throw CheckFailure(description: "The unit register separates active, vacant and upcoming units")
    }
    let valuation = EstateValuationChange(properties: [property, other], through: day)
    guard valuation?.property.id == property.id, valuation?.entry.id == recent.id, valuation?.delta == 20_000 else {
      throw CheckFailure(description: "Compare a valuation with the preceding valuation of the same property")
    }
    guard EstateValuationChange.hasComparableHistory([property], from: "2026-11-01", through: day),
      !EstateValuationChange.hasComparableHistory([other], from: "2026-01-01", through: day) else {
      throw CheckFailure(description: "A single valuation is a snapshot, not a valuation trend")
    }
    let constructionValue = RealEstateEntry(kind: .valuation, name: "Construction valuation", day: day,
      values: ["amount": "430000"])
    let building = RealEstateProperty(name: "Construction", status: .planning, entries: [constructionValue])
    let groups = EstateValuationGroups([property, building], at: day)
    guard groups.holdings.map(\.id) == [property.id], groups.construction.map(\.id) == [building.id],
      groups.latestHolding?.entry.id == recent.id, groups.latestConstruction?.entry.id == constructionValue.id else {
      throw CheckFailure(description: "A newer construction valuation must remain distinct from the latest holding valuation")
    }
    let project = RealEstateProperty(name: "New construction", status: .planning)
    guard EstateWorkspaceSelection.constructionProjects([property, project]).map(\.id) == [project.id],
      EstateWorkspaceSelection.constructionProjects([property]).isEmpty else {
      throw CheckFailure(description: "The construction page can select a sole project without changing the global property filter")
    }

    var selection = EstateWorkspaceSelection(propertyID: property.id)
    let available: Set<String> = ["2026-08", "2026-10", "2026-11"]
    guard EstateWorkspaceSelection.cashPeriod(selected: "2026-08", available: available) == "2026-08",
      EstateWorkspaceSelection.cashPeriod(selected: "2026", available: available) == "2026-11" else {
      throw CheckFailure(description: "Keep the cash-flow selection when the bucket exists and otherwise use the latest bucket")
    }
    guard EstateWorkspaceSelection.cashPeriods(from: "2026-06-01", through: day, yearly: false)
      == ["2026-06", "2026-07", "2026-08", "2026-09", "2026-10", "2026-11"] else {
      throw CheckFailure(description: "Keep all six months visible even when some have no postings")
    }
    let rent = RealEstateEntry(kind: .rent, name: "Rent", day: "2026-11-12", values: ["amount": "565"])
    let purchase = RealEstateEntry(kind: .purchasePayment, name: "Installment", day: rent.day)
    let planned = RealEstateEntry(kind: .expense, name: "Planned expense", day: rent.day, planned: true)
    let interest = RealEstateEntry(kind: .constructionInterest, name: "Interest", day: rent.day)
    let operating = [rent, purchase, planned, interest].filter(EstateJournalFilter.operating.includes)
    guard operating.map(\.id) == [rent.id, interest.id], EstateJournalFilter.all.includes(purchase),
      EstateJournalFilter.receipts([rent.id]).includes(rent),
      !EstateJournalFilter.receipts([rent.id]).includes(interest) else {
      throw CheckFailure(description: "Operating journal entries match the cash-flow population, and rent receipts retain their IDs")
    }
    selection.openJournal(bucket: "2026-11", through: day)
    let calendar = Calendar.current
    guard let range = selection.journalDates, selection.propertyID == property.id,
      calendar.component(.day, from: range.lowerBound) == 1,
      calendar.component(.day, from: range.upperBound) == 27 else {
      throw CheckFailure(description: "Open the selected month in the journal while preserving the property and reporting cutoff")
    }
    selection.openJournal(bucket: "2026-10", through: day)
    guard let full = selection.journalDates, calendar.component(.day, from: full.upperBound) == 31 else {
      throw CheckFailure(description: "Use the whole month for a historical cash-flow bucket")
    }
    selection.openJournal(bucket: "2026-11", through: "2026-11-20", from: "2026-11-09")
    guard let partial = selection.journalDates, calendar.component(.day, from: partial.lowerBound) == 9,
      calendar.component(.day, from: partial.upperBound) == 20 else {
      throw CheckFailure(description: "The journal must intersect the chart bucket with a custom report range")
    }
    selection.openJournal(bucket: "2026-13", through: day)
    guard selection.journalDates == nil, selection.propertyID == property.id else {
      throw CheckFailure(description: "Invalid periods leave the shared property selection intact")
    }
  }

  private static func checkInstallmentPaymentFunding() throws {
    let day = "2027-04-01"
    let loan = RealEstateEntry(kind: .loan, name: "Bank", day: "2026-09-01", values: ["amount": "280000"])
    let milestone = RealEstateEntry(kind: .milestone, name: "Shell and roof", day: day, planned: true,
      values: ["amount": "120400"])
    let planned = RealEstateEntry(kind: .draw, name: "Scheduled draw", day: day, planned: true,
      values: ["amount": "100000", "milestoneID": milestone.id.uuidString], relatedID: loan.id)
    let property = RealEstateProperty(name: "Installment", status: .planning, entries: [loan, milestone, planned])
    let document = PortfolioDocument()
    typealias Payment = RealEstateInstallmentPayment
    func payment(in property: RealEstateProperty) -> Payment {
      Payment(property: property, milestone: milestone, document: document, day: day)
    }
    let direct = try payment(in: property).prepare(paid: 120_400, funding: .direct(loanID: loan.id, amount: 100_000),
      latestDay: day, paymentName: "Purchase payment", drawName: "Draw")
    try Payment.validateLinks(in: direct.property)
    let directEntries = direct.property.confirmed(.draw, through: day)
    guard directEntries.map(\.id) == [planned.id], direct.balance == 100_000, direct.available == 180_000,
      direct.paid - direct.funded == 20_400, direct.outstanding == 0,
      payment(in: direct.property).installment.outstandingPayment == 0,
      payment(in: direct.property).installment.disbursed == 100_000 else {
      throw CheckFailure(description: "The direct payment must record both movements and confirm the matching scheduled draw")
    }
    do {
      _ = try payment(in: direct.property).prepare(paid: 120_400, funding: .equity,
        latestDay: day, paymentName: "Duplicate", drawName: "Draw")
      throw CheckFailure(description: "A fully paid installment must reject a second payment")
    } catch Payment.InputError.paymentAmount {}

    let advance = RealEstateEntry(kind: .draw, name: "Advance", day: "2027-03-30",
      values: ["amount": "100000"], relatedID: loan.id)
    var received = property
    received.entries = [loan, milestone, advance]
    let linked = try payment(in: received).prepare(paid: 60_000, funding: .existing(drawID: advance.id),
      latestDay: day, paymentName: "Purchase payment", drawName: "Draw")
    try Payment.validateLinks(in: linked.property)
    let remaining = payment(in: linked.property)
    guard linked.property.confirmed(.draw, through: day).map(\.id) == [advance.id],
      linked.balance == 100_000, linked.available == 180_000, linked.funded == 60_000,
      linked.outstanding == 60_400, remaining.existingDraws.first?.available == 40_000,
      remaining.installment.disbursed == 100_000 else {
      throw CheckFailure(description: "Allocating a recorded advance must preserve debt and reserve only the amount used")
    }
    let equity = try remaining.prepare(paid: 60_400, funding: .equity, latestDay: day,
      paymentName: "Own funds", drawName: "Draw")
    guard equity.funded == 0, equity.outstanding == 0,
      equity.property.confirmed(.draw, through: day).map(\.id) == [advance.id] else {
      throw CheckFailure(description: "A payment from own funds must leave loan movements unchanged")
    }
    var legacy = linked.property
    let legacyPayment = RealEstateEntry(kind: .purchasePayment, name: "Legacy payment", day: day,
      values: ["amount": "40400", "milestoneID": milestone.id.uuidString])
    legacy.entries.append(legacyPayment)
    guard payment(in: legacy).existingDraws.isEmpty else {
      throw CheckFailure(description: "Legacy payments must reserve funding already attributed to their milestone")
    }
    var reducedCredit = property
    reducedCredit.entries.append(.init(kind: .draw, name: "Later draw", day: "2027-06-01",
      values: ["amount": "200000"], relatedID: loan.id))
    do {
      _ = try payment(in: reducedCredit).prepare(paid: 120_400, funding: .direct(loanID: loan.id, amount: 100_000),
        latestDay: day, paymentName: "Purchase payment", drawName: "Draw")
      throw CheckFailure(description: "A backdated draw must respect credit already used by later confirmed entries")
    } catch Payment.InputError.creditExceeded {}
  }

  @MainActor private static func checkReleaseRealEstateWorkflows(in folder: URL) throws {
    let day = "2026-11-26"
    let loan = RealEstateEntry(kind: .loan, name: "KfW", day: "2026-09-01", values: ["amount": "150000"])
    let bank = RealEstateEntry(kind: .loan, name: "Bank", day: loan.day, values: ["amount": "280000"])
    let acquisition = RealEstateEntry(kind: .acquisition, name: "Purchase", day: loan.day, values: ["amount": "430000"])
    let milestone = RealEstateEntry(kind: .milestone, name: "First installment", day: day, planned: true, values: ["rate": "25"])
    let draw = RealEstateEntry(kind: .draw, name: "Draw", day: day,
      values: ["amount": "107500", "milestoneID": milestone.id.uuidString], relatedID: loan.id)
    let payment = RealEstateEntry(kind: .purchasePayment, name: "Installment", day: day,
      values: ["amount": "90000", "milestoneID": milestone.id.uuidString])
    let project = RealEstateProperty(name: "Construction with finance", status: .planning, entries: [
      acquisition, loan, bank, milestone, draw, payment,
      .init(kind: .balance, name: "Undrawn bank loan", day: day, values: ["amount": "0"], relatedID: bank.id)
    ])
    var document = PortfolioDocument()
    document.realEstate = [project]
    let finance = RealEstateFinancingReport(properties: [project], document: document, at: day)
    let overview = try CombinedWealthReport(document: document, day: day).wealth
    guard finance.commitments == 430_000, finance.remainingCredit == 322_500, finance.current.total == 107_500,
      overview.estate.value == 0, overview.outstandingDebt == 107_500, overview.netWorth == -107_500 else {
      throw CheckFailure(description: "A native construction draw should affect debt, not the purchase or its credit limit")
    }
    let installment = RealEstateConstructionInstallment(milestone: milestone, property: project, through: day, in: document)
    guard installment.expected == 107_500, installment.paid == 90_000, installment.disbursed == 107_500,
      installment.outstandingPayment == 17_500, installment.fundingGap == 0 else {
      throw CheckFailure(description: "A drawdown and a supplier payment must be tracked independently")
    }
    let partial = EstateInstallmentProgress(milestone: milestone, property: project, through: day, in: document)
    guard partial.paymentStatus == .partial, partial.drawPercent == 100, let percent = partial.paymentPercent,
      abs(percent - 90_000.0 / 107_500 * 100) < 0.000_001 else {
      throw CheckFailure(description: "The installment row must show payment and draw progress independently")
    }
    var drawOnly = project
    drawOnly.entries.removeAll { $0.id == payment.id }
    let funded = EstateInstallmentProgress(milestone: milestone, property: drawOnly, through: day, in: document)
    var settled = payment
    settled.values["amount"] = "107500"
    drawOnly.entries.append(settled)
    let paid = EstateInstallmentProgress(milestone: milestone, property: drawOnly, through: day, in: document)
    guard funded.paymentStatus == .open, funded.paymentPercent == 0, funded.drawPercent == 100,
      paid.paymentStatus == .paid, paid.paymentPercent == 100 else {
      throw CheckFailure(description: "A fully funded installment stays open until its purchase payment is booked")
    }
    let next = RealEstateEntry(kind: .milestone, name: "Next installment", day: "2027-04-01", planned: true,
      values: ["rate": "75"])
    let scheduled = EstateInstallmentProgress(milestone: next, property: project, through: day, in: document)
    guard scheduled.paymentStatus == .scheduled, scheduled.paymentPercent == 0, scheduled.drawPercent == 0 else {
      throw CheckFailure(description: "A future milestone without a payment must appear as scheduled")
    }
    drawOnly.entries[drawOnly.entries.count - 1].transactionID = "missing"
    let unverified = EstateInstallmentProgress(milestone: milestone, property: drawOnly, through: day, in: document)
    guard unverified.paymentStatus == .unavailable, unverified.paymentPercent == nil, unverified.drawPercent == 100 else {
      throw CheckFailure(description: "An unresolved payment link must not turn the installment into an unpaid zero")
    }
    let start = "2026-02-01"
    let unit = RealEstateEntry(kind: .unit, name: "Unit", day: start)
    let lease = RealEstateEntry(kind: .lease, name: "Part-month lease", day: "2026-02-15",
      values: ["amount": "800", "parking": "100", "utilities": "100", "dueDay": "3"], relatedID: unit.id)
    let receipt = RealEstateEntry(kind: .rent, name: "Part payment", day: "2026-02-16",
      values: ["amount": "275", "period": "2026-02"], relatedID: lease.id)
    let reserve = RealEstateEntry(kind: .reserve, name: "Reserve", day: receipt.day, values: ["amount": "25"])
    let tax = RealEstateEntry(kind: .taxPayment, name: "Tax", day: "2027-07-15",
      values: ["amount": "70", "taxYear": "2026", "direction": "payment"])
    var rental = RealEstateProperty(name: "Native rental", debtFree: true, entries: [unit, lease, receipt, reserve, tax])
    let overdue = RealEstateRentPosition.monthly("2026-02", through: "2026-02-28", property: rental, in: document).first
    guard overdue?.scheduled == 500, overdue?.remaining == 225, overdue?.dueOn == lease.day else {
      throw CheckFailure(description: "Partial months and partial payments must reconcile")
    }
    let overlapping = RealEstateEntry(kind: .lease, name: "Overlapping lease", day: "2026-02-28",
      values: ["amount": "200"], relatedID: unit.id)
    if case .success = Result(catching: { try RealEstateStore.normalize(overlapping, in: rental, document: document) }) {
      throw CheckFailure(description: "Overlapping leases must be rejected from the regular editor")
    }
    let movements = rental.entries.map { RealEstateMovement(entry: $0, property: rental) }
    let totals = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 7, includeReserves: true)
    guard let february = totals["2026-02"] ?? nil, february.net == 275, february.reserveMovements == -25,
      tax.cashAmount == -70, totals["2027-07"] == nil else {
      throw CheckFailure(description: "Recorded tax payments remain separate from operating cash and reserves")
    }
    rental.status = .archived
    rental.archivedOn = "2027-08-01"
    rental.entries.append(.init(kind: .valuation, name: "Market value", day: start, values: ["amount": "125000"]))
    document.realEstate = [project, rental]
    let history = try RealEstateHoldingsHistory(document: document, through: "2027-09-01", from: start)
    guard history.points.first?.value == 125_000,
      history.points.first(where: { $0.day == rental.archivedOn })?.value == 0 else {
      throw CheckFailure(description: "Archiving must preserve values before the archive date")
    }
    let url = folder.appendingPathComponent("release-real-estate.sqlite")
    let store = try PortfolioStore.createNew(url)
    try store.save(document, name: "Release records")
    guard try PortfolioStore.openExisting(url).snapshot().document.realEstate == document.realEstate else {
      throw CheckFailure(description: "Construction payments, booked taxes and archive dates must survive reopening")
    }
    let backup = folder.appendingPathComponent("release-real-estate-backup.sqlite")
    try store.backup(to: backup)
    guard try PortfolioStore.openExisting(backup).snapshot().document.realEstate == document.realEstate else {
      throw CheckFailure(description: "Retain the release records when restoring a separate SQLite backup")
    }
  }

  private static func checkMixedPropertyPortfolio() throws {
    let today = "2026-12-31"
    let account = Account(id: "combined-cash", name: "Checking", currency: "EUR")
    let depot = Portfolio(id: "combined-depot", name: "Depot", referenceAccountId: account.id)
    let stock = Security(id: "combined-stock", name: "Synthetic share", currency: "EUR",
      prices: [.init(date: "2026-01-01", value: "100"), .init(date: today, value: "125")])
    var document = PortfolioDocument(securities: [stock], accounts: [account], portfolios: [depot], transactions: [
      .init(id: "checking-deposit", ownerType: "account", ownerId: account.id, type: "DEPOSIT",
        date: "2021-01-01", amount: "50000", currency: "EUR", shares: "0"),
      .init(id: "stock-opening", ownerType: "portfolio", ownerId: depot.id, type: "DELIVERY_INBOUND",
        date: "2026-01-01", amount: "2000", currency: "EUR", shares: "20", securityId: stock.id)
    ])
    let months = (2021...2026).flatMap { year in
      (1...12).map { month in String(format: "%04d-%02d-01", year, month) }
    }
    document.realEstate = (0..<24).map { index in
      let valuation = RealEstateEntry(kind: .valuation, name: "Market value", day: "2021-01-01",
        values: ["amount": "200000"])
      let incoming = months.map { day in
        RealEstateEntry(kind: .rent, name: "Rent", day: day, values: ["amount": "700"])
      }
      let outgoing = months.map { day in
        RealEstateEntry(kind: .expense, name: "Expense", day: day, values: ["amount": "200"])
      }
      return RealEstateProperty(name: "Property \(index)", debtFree: true, entries: [valuation] + incoming + outgoing)
    }
    let start = ContinuousClock.now
    let overview = try CombinedWealthReport(document: document, day: today)
    let history = try overview.history(from: "2026-01-01")
    guard overview.wealth.securities == 2_500, overview.wealth.cash == 50_000,
      overview.wealth.netWorth == 4_852_500, overview.wealth.estate.cashFlow == 12_000,
      history.points.last?.netWorth == overview.wealth.netWorth, overview.gaps.isEmpty else {
      throw CheckFailure(description: "Keep complete totals and history in a mixed portfolio with 3,456 property postings")
    }
    print("Synthetic mixed portfolio (24 properties, 3,456 postings): \(start.duration(to: .now))")
  }


  private static func checkLoanProjectionAndLegacyRecords(in folder: URL) throws {
    let loan = RealEstateEntry(kind: .loan, name: "Fixed loan", day: "2026-01-01", planned: true,
      values: ["amount": "120000", "rate": "6", "monthly": "1000", "fixedYears": "1"])
    var property = RealEstateProperty(name: "Loan example", status: .planning, entries: [
      .init(kind: .acquisition, name: "Purchase", day: "2026-01-01", planned: true,
        values: ["amount": "120000", "fees": "2000"]),
      loan,
      .init(kind: .tax, name: "Former tax inputs", day: loan.day, planned: true, values: ["rate": "35"]),
      .init(kind: .document, name: "Former property document", day: loan.day, values: ["file": "/example.pdf"])
    ])
    var document = PortfolioDocument()
    let plan = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2, useActual: false)
    guard let first = plan.months.first, first.interest == 600, first.principal == 400,
      first.debt == 119_600, first.drawdowns == 120_000, first.purchasePayments == 122_000,
      plan.years.first?.debt == parse("115065.78"), plan.years.last?.debt == nil,
      plan.issues.contains(.refinancing(loan.id, "2026-12-31"))
    else { throw CheckFailure(description: "Expected the monthly annuity and open refinancing to reconcile") }

    property.entries.append(.init(kind: .refinance, name: "Refinance", day: "2027-01-01", planned: true,
      values: ["amount": "115065.78", "rate": "4", "monthly": "1200", "fixedYears": "10"], relatedID: loan.id))
    property.planningBaseline = try JSONDecoder().decode(RealEstatePlanningBaseline.self,
      from: Data(#"{"approvedOn":"2026-01-01","months":{"2026-01-31":{"rent":"810"}}}"#.utf8))
    property.planningHistory = property.planningBaseline.map { [$0] }
    property.planningClosedThrough = "2026-01-31"
    let financed = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2)
    guard financed.years.last?.debt != nil,
      !financed.issues.contains(.refinancing(loan.id, "2026-12-31"))
    else { throw CheckFailure(description: "Dated refinancing should extend the loan forecast") }

    document.realEstate = [property]
    let url = folder.appendingPathComponent("legacy-estate.sqlite")
    let store = try PortfolioStore.createNew(url)
    try store.save(document, name: "Legacy property records")
    guard try PortfolioStore.openExisting(url).snapshot().document.realEstate == [property]
    else { throw CheckFailure(description: "Earlier planning and document records must survive reopening") }
    let knownSections = RealEstateSection.allCases.map(\.rawValue)
    guard !knownSections.contains("planning"), !knownSections.contains("documents") else {
      throw CheckFailure(description: "The removed sections must not be available in the property workspace")
    }
  }

  @MainActor private static func checkEditorValidation() throws {
    let document = PortfolioDocument()
    let property = try RealEstateExample.workbook()
    var acquisition = RealEstateEntry(kind: .acquisition, name: "Purchase", day: "2026-09-01", planned: true,
      values: ["unitPrice": "400.000,00", "parkingPrice": "30.000,00", "notary": "5.000,00", "transferTax": "15.000,00",
        "completion": "2027-09-01"])
    let draft = try RealEstateStore.normalize(acquisition, in: property, document: document)
    guard draft.number("amount") == 430_000, draft.number("fees") == 20_000 else {
      throw CheckFailure(description: "Itemized acquisition values must replace archived aggregates")
    }
    acquisition.values["completion"] = "2026-02-28"
    let invalidMilestone = RealEstateEntry(kind: .milestone, name: "Build", day: acquisition.day, planned: true,
      values: ["rate": "101"])
    let invalidExpense = RealEstateEntry(kind: .expense, name: "Expense", day: acquisition.day,
      values: ["amount": "100", "eligible": "101"])
    for input in [acquisition, invalidMilestone, invalidExpense] {
      if case .success = Result(catching: { try RealEstateStore.normalize(input, in: property, document: document) }) {
        throw CheckFailure(description: "An invalid editor draft would be saved: " + input.kind.rawValue)
      }
    }
  }

  @MainActor private static func checkJournalPaymentRegressions() throws {
    let day = "2026-11-12"
    var document = PortfolioDocument()
    document.accounts = [.init(id: "estate-cash", name: "Property account", currency: "EUR")]
    let transaction = Transaction(id: "rent-receipt", ownerType: "account", ownerId: "estate-cash",
      type: "DEPOSIT", date: day, amount: "1130", currency: "EUR", shares: "0")
    document.transactions = [transaction]
    var selection = EstateWorkspaceSelection(propertyID: UUID())
    selection.openJournal(bucket: "2024-02", through: "2024-03-05")
    let dateFormat = ISO8601DateFormatter()
    dateFormat.formatOptions = [.withFullDate]
    dateFormat.timeZone = .current
    guard let february = selection.journalDates,
      dateFormat.string(from: february.lowerBound) == "2024-02-01",
      dateFormat.string(from: february.upperBound) == "2024-02-29" else {
      throw CheckFailure(description: "Journal drill-down includes leap day in a completed February bucket")
    }
    selection.openJournal(bucket: "2026", through: day, from: "2026-10-15")
    guard let year = selection.journalDates, dateFormat.string(from: year.lowerBound) == "2026-10-15",
      dateFormat.string(from: year.upperBound) == day else {
      throw CheckFailure(description: "Yearly journal drill-down intersects both report boundaries")
    }
    selection.openJournal(bucket: "2026-10", through: day, from: "2026-11-01")
    guard selection.journalDates == nil, selection.propertyID != nil else {
      throw CheckFailure(description: "A disjoint bucket clears journal dates without losing the property selection")
    }
    let lease = RealEstateEntry(kind: .lease, name: "Lease", day: "2026-01-01", values: ["amount": "900"])
    let rent = RealEstateEntry(kind: .rent, name: "Receipt", day: day,
      values: ["amount": "900", "utilities": "180", "parking": "50", "period": "2026-10"],
      relatedID: lease.id, transactionID: transaction.id)
    let property = RealEstateProperty(name: "Rental", entries: [lease, rent])
    let normalized = try RealEstateStore.normalize(rent, in: property, document: document)
    guard normalized.id == rent.id, normalized.relatedID == lease.id,
      normalized.transactionID == transaction.id, normalized.cashAmount == 1_130 else {
      throw CheckFailure(description: "Assign the full rent including utilities and parking without changing record identity")
    }
    let october = RealEstateRentPosition.monthly("2026-10", through: day, property: property, in: document).first
    let november = RealEstateRentPosition.monthly("2026-11", through: day, property: property, in: document).first
    guard october?.received == 1_130, october?.credit == 230, november?.received == 0,
      november?.remaining == 900 else {
      throw CheckFailure(description: "A late receipt reconciles its assigned rent month rather than its booking month")
    }
    var planned = rent
    planned.planned = true
    let draft = try RealEstateStore.normalize(planned, in: property, document: document)
    guard draft.transactionID == nil, !EstateJournalFilter.operating.includes(draft),
      !EstateJournalFilter.receipts([draft.id]).includes(draft) else {
      throw CheckFailure(description: "A planned receipt drops the account assignment and stays out of actual payment filters")
    }
    for field in ["date", "currency", "amount", "type", "ownerType"] {
      var changed = transaction
      switch field {
      case "date": changed.date = "2026-11-13"
      case "currency": changed.currency = "USD"
      case "amount": changed.amount = "900"
      case "type": changed.type = "REMOVAL"
      default: changed.ownerType = "portfolio"
      }
      var stale = document
      stale.transactions = [changed]
      guard !rent.hasCurrentLink(in: stale, currency: property.currency),
        (try? RealEstateStore.normalize(rent, in: property, document: stale)) == nil,
        RealEstateRentPosition.monthly("2026-10", through: day, property: property, in: stale).first?.remaining == nil else {
        throw CheckFailure(description: "A changed linked transaction must invalidate the receipt and editor: " + field)
      }
    }
    var wrongRelation = rent
    wrongRelation.relatedID = UUID()
    guard (try? RealEstateStore.normalize(wrongRelation, in: property, document: document)) == nil else {
      throw CheckFailure(description: "A payment cannot retain an assignment to a missing lease")
    }
    wrongRelation.relatedID = rent.id
    guard (try? RealEstateStore.normalize(wrongRelation, in: property, document: document)) == nil else {
      throw CheckFailure(description: "A rent assignment must reference a lease, not another payment")
    }
    let reserve = RealEstateEntry(kind: .reserve, name: "Reserve contribution", day: day, values: ["amount": "100"])
    let refund = RealEstateEntry(kind: .reserve, name: "Reserve withdrawal", day: day,
      values: ["amount": "25", "direction": "refund"])
    let expense = RealEstateEntry(kind: .expense, name: "Repair", day: day, values: ["amount": "200"])
    let purchase = RealEstateEntry(kind: .purchasePayment, name: "Purchase installment", day: day,
      values: ["amount": "50000"])
    let entries = [rent, reserve, refund, expense, purchase, draft]
    let rows = entries.map { RealEstateMovement(entry: $0, property: property) }
    let operating = RealEstateCashTotals.aggregate(rows, in: document, bucketLength: 7)["2026-11"] ?? nil
    let reserves = RealEstateCashTotals.aggregate(rows, in: document, bucketLength: 7,
      includeReserves: true)["2026-11"] ?? nil
    guard operating?.net == 930, operating?.reserveMovements == 0,
      reserves?.net == 930, reserves?.reserveMovements == -75 else {
      throw CheckFailure(description: "Reserve movements are optional and separate; purchase installments and drafts do not enter operating cash flow")
    }
    guard entries.filter(EstateJournalFilter.operating.includes).map(\.id) == [rent.id, expense.id],
      entries.filter(EstateJournalFilter.receipts(Set(entries.map(\.id))).includes).map(\.id) == [rent.id] else {
      throw CheckFailure(description: "Receipt drill-down rejects other booking types even when their IDs are selected")
    }
  }

  private static func checkOccupancyAndValuationBoundaries() throws {
    let unit = RealEstateEntry(kind: .unit, name: "Owner apartment", day: "2026-01-01", values: ["use": "owner"])
    let unknown = RealEstateEntry(kind: .unit, name: "Legacy apartment", day: unit.day)
    let planned = RealEstateEntry(kind: .unit, name: "Draft apartment", day: unit.day, planned: true)
    let lease = RealEstateEntry(kind: .lease, name: "Lease", day: "2026-10-01",
      values: ["until": "2026-11-15"], relatedID: unit.id)
    let vacancy = RealEstateEntry(kind: .vacancy, name: "Vacancy", day: "2026-11-15",
      values: ["until": "2026-11-20"], relatedID: unit.id)
    var property = RealEstateProperty(name: "Occupancy", entries: [unit, unknown, planned, lease, vacancy])
    guard property.unitUse(unit, at: "2026-11-15") == "rented",
      property.unitUse(unit, at: "2026-11-16") == "vacant",
      property.unitUse(unit, at: "2026-11-20") == "vacant",
      property.unitUse(unit, at: "2026-11-21") == "owner" else {
      throw CheckFailure(description: "An active lease takes precedence over vacancy; inclusive end dates restore explicit owner use afterward")
    }
    let usage = EstateUnitUsage(property: property, units: [unit, unknown, planned], at: "2026-11-21")
    guard usage.active == 2, usage.ownerUsed == 1, usage.vacant == 0, usage.rented == 0, usage.planned == 1 else {
      throw CheckFailure(description: "Legacy unknown use must not be counted as vacancy and draft units must not be active")
    }
    property.handoverDay = "2026-12-01"
    let construction = EstateUnitUsage(property: property, units: [unit, unknown, planned], at: "2026-11-21")
    guard construction.active == 0, construction.ownerUsed == 0, construction.rented == 0,
      construction.vacant == 0, construction.planned == 1 else {
      throw CheckFailure(description: "Units before handover must not inflate current occupancy")
    }
    let first = RealEstateEntry(kind: .valuation, name: "First appraisal", day: "2026-10-01", values: ["amount": "200000"])
    var duplicate = first
    duplicate.id = UUID()
    property.entries = [first, duplicate,
      .init(kind: .valuation, name: "Draft appraisal", day: "2026-11-01", planned: true, values: ["amount": "250000"]),
      .init(kind: .valuation, name: "Future appraisal", day: "2026-12-01", values: ["amount": "300000"])]
    guard !EstateValuationChange.hasComparableHistory([property], from: "2026-10-01", through: "2026-11-27"),
      EstateValuationChange(properties: [property], through: "2026-11-27")?.delta == nil else {
      throw CheckFailure(description: "Same-day duplicates, drafts and future appraisals cannot manufacture a valuation trend")
    }
    property.entries.append(.init(kind: .valuation, name: "Revised appraisal", day: "2026-11-10", values: ["amount": "190000"]))
    guard EstateValuationChange(properties: [property], through: "2026-11-27")?.delta == -10_000,
      EstateValuationChange.hasComparableHistory([property], from: "2026-11-10", through: "2026-11-27"),
      !EstateValuationChange.hasComparableHistory([property], from: "2026-11-11", through: "2026-11-27") else {
      throw CheckFailure(description: "Valuation changes preserve losses and require a comparison event inside the selected period")
    }
  }

  private static func checkCombinedDebtEventBoundaries() throws {
    let loan = RealEstateEntry(kind: .loan, name: "Loan", day: "2026-10-01", values: ["amount": "100000"])
    var property = RealEstateProperty(name: "Handover", entries: [loan,
      .init(kind: .balance, name: "Undrawn", day: loan.day, values: ["amount": "0"], relatedID: loan.id),
      .init(kind: .draw, name: "Advance", day: "2026-10-02", values: ["amount": "40000"], relatedID: loan.id),
      .init(kind: .balance, name: "Unchanged statement", day: "2026-10-03", values: ["amount": "40000"], relatedID: loan.id),
      .init(kind: .payment, name: "Principal", day: "2026-10-04", values: ["amount": "1000"], relatedID: loan.id),
      .init(kind: .valuation, name: "Appraisal", day: "2026-10-05", values: ["amount": "100000"])
    ])
    property.handoverDay = "2026-10-05"
    var document = PortfolioDocument()
    document.realEstate = [property]
    let report = try CombinedWealthReport(document: document, day: "2026-10-06")
    let history = try report.history(from: loan.day).points
    let markers = history.filter { $0.constructionDebtOnRecordedDate != nil }
    guard markers.map(\.day) == ["2026-10-02", "2026-10-04"],
      markers.map(\.constructionDebtOnRecordedDate) == [Decimal(40_000), Decimal(39_000)] else {
      throw CheckFailure(description: "Construction debt markers record changed balances including repayments, not zero openings or unchanged statements")
    }
    guard history.first(where: { $0.day == "2026-10-04" })?.propertyEquity == -39_000,
      history.first(where: { $0.day == property.handoverDay })?.propertyEquity == 61_000,
      history.last?.netWorth == report.wealth.netWorth, report.wealth.netWorth == 61_000 else {
      throw CheckFailure(description: "At handover the property contribution switches from construction debt to equity without subtracting debt twice")
    }
    let clipped = try report.history(from: "2026-10-03").points
    guard clipped.first?.propertyEquity == -40_000, clipped.first?.constructionDebtOnRecordedDate == 40_000,
      clipped.last?.netWorth == 61_000 else {
      throw CheckFailure(description: "A clipped history retains its recorded opening construction balance and current valuation")
    }
  }

  @MainActor private static func checkLocalWorkbook(at path: String, in folder: URL) throws {
    let property = try RealEstateWorkbook.load(URL(fileURLWithPath: path))
    var document = PortfolioDocument()
    document.realEstate = [property]
    let acquired = property.entries.first { $0.kind == .acquisition }
    let plan = RealEstateProjection(property: property, document: document, at: "2026-11-26", horizon: 35)
    guard property.sourceSheets?.count == 13,
      let unit = acquired?.number("unitPrice"), let parking = acquired?.number("parkingPrice"),
      plan.purchasePrice == unit + parking, plan.months.count > 360,
      plan.years.first(where: { $0.id == "2028" })?.debt != nil,
      property.entries.allSatisfy({ $0.planned && [.acquisition, .unit, .loan, .milestone].contains($0.kind) })
    else { throw CheckFailure(description: "Expected acquisition and loan terms with an unchanged workbook archive") }
    let database = folder.appendingPathComponent("luma-workbook.sqlite")
    try PortfolioStore.createNew(database).save(document, name: "LUMA9 workbook")
    let readback = try PortfolioStore.openExisting(database).snapshot().document
    guard readback.realEstate == [property] else {
      throw CheckFailure(description: "Imported property records and worksheets must survive reopening")
    }
  }

  private static func parse(_ raw: String) -> Decimal? { Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) }


  private static func checkActivationAndBackup(in folder: URL) throws {
    let property = try RealEstateExample.workbook()
    let day = "2027-09-01"
    var draft = EstateActivation(property: property, day: day)
    draft.marketValue = "410000"
    draft.leaseUnit = property.entries.first(where: { $0.kind == .unit })?.id
    draft.leaseDay = "2027-09-03"
    draft.leaseRent = "820"
    draft.leaseParking = "90"
    let loans = property.entries.filter { $0.kind == .loan }
    guard loans.count == 2, (try? draft.prepare(through: day)) == nil else {
      throw CheckFailure(description: "Require an actual balance for every applicable loan")
    }
    for loan in loans { draft.balances[loan.id] = "100000" }
    let next = try draft.prepare(through: day)
    guard next.belongsToHoldings(at: day), next.handoverDay == day,
      next.value(at: day) == 410_000, next.debt(at: day) == 200_000,
      next.confirmed(.unit, through: day).count == 1, next.confirmed(.lease, through: "2027-09-03").count == 1
    else { throw CheckFailure(description: "Activate and date acquisition, balances, units and lease together") }
    var tracked = property
    for index in tracked.entries.indices where tracked.entries[index].kind == .loan {
      tracked.entries[index].tracksLoanFromStart = true
    }
    tracked.entries.append(.init(kind: .draw, name: "First draw", day: loans[0].day,
      values: ["amount": "100000"], relatedID: loans[0].id))
    var trackedDraft = EstateActivation(property: tracked, day: day)
    trackedDraft.marketValue = "410000"
    let activated = try trackedDraft.prepare(through: day, in: PortfolioDocument())
    guard activated.debt(at: day) == 100_000, activated.confirmed(.balance, through: day).isEmpty else {
      throw CheckFailure(description: "Handover uses known balances without recording duplicate statements")
    }
    let store = try PortfolioStore.createNew(folder.appendingPathComponent("activation.sqlite"))
    var doc = PortfolioDocument()
    doc.realEstate = [property]
    try store.save(doc, name: "Planning")
    doc.realEstate = [next]
    try store.save(doc, name: "Activate property")
    try store.undo()
    guard try store.snapshot().document.realEstate == [property] else {
      throw CheckFailure(description: "Undo should restore the entire planned property")
    }
    try store.redo()
    let backup = folder.appendingPathComponent("restored.sqlite")
    try store.backup(to: backup)
    let restored = try PortfolioStore.openExisting(backup).snapshot().document
    guard restored.realEstate == [next] else {
      throw CheckFailure(description: "Backup must retain activation, confirmed records and Excel source")
    }
  }

  private static func checkWorkbookActual() throws {
    var property = try RealEstateExample.workbook()
    let day = "2028-12-31"
    func make(_ day: String, kind: RealEstateKind = .rent) throws -> RealEstateEntry {
      try EstateWorkbookActual.entry(property: property, sheet: "Jahres-Cashflow-Ist", cell: "c7",
        day: day, through: "2028-12-31", kind: kind, amount: "1200", name: "")
    }
    let row = try make(day)
    guard !row.planned, row.transactionID == nil, row.number("amount") == 1_200,
      row.values["workbookActualCell"] == "Jahres-Cashflow-Ist!C7",
      (try? make("2029-01-01")) == nil, (try? make(day, kind: .expense)) == nil
    else { throw CheckFailure(description: "Validate source, amount, sign and actual date for each payment") }
    property.entries.append(row)
    let incoming = try RealEstateExample.workbook(updated: true)
    property = EstateWorkbookUpdate(incoming: incoming, target: property).property
    guard property.entries.contains(row), (try? make("2028-12-01")) == nil
    else { throw CheckFailure(description: "Workbook refresh must retain and deduplicate the individual payment") }
    var other = try RealEstateExample.workbook()
    other.name = "Other address"
    guard other.id != property.id, !other.entries.contains(row) else {
      throw CheckFailure(description: "Updates must stay scoped to the selected property")
    }
    let invalid = [RealEstateSourceSheet(id: "Eingaben", rows: [.init(id: 1, cells: ["B1": "Other layout"])])]
    guard (try? RealEstateWorkbook.map(sheets: invalid, filename: "Other layout.xlsx")) == nil
    else { throw CheckFailure(description: "Reject unknown worksheet layouts") }
  }

  private static func checkOwnershipSaleAndClassification() throws {
    let date = "2026-10-31"
    let usd = RealEstateProperty(name: "Shared property", currency: "USD", sharePercent: "50",
      status: .sold, debtFree: true, entries: [
        .init(kind: .acquisition, name: "Acquired", day: "2026-01-01", values: ["amount": "200000"]),
        .init(kind: .valuation, name: "Valuation", day: "2026-01-01", values: ["amount": "200000"]),
        .init(kind: .sale, name: "Sold", day: "2026-11-01", values: ["amount": "207000"])
      ])
    let account = Account(id: "checking", name: "Cash", currency: "EUR")
    let group = Classification(id: "asset-class", name: "Asset classes", children: [
      Classification(id: "stocks", name: "Stocks", assignments: [.init(vehicleId: account.id, weight: "2500")]),
      Classification(id: "crypto", name: "Crypto"),
      Classification(id: "metals", name: "Precious metals")
    ])
    var doc = PortfolioDocument(accounts: [account], transactions: [
      Transaction(id: "deposit", ownerType: "account", ownerId: account.id, type: "DEPOSIT",
        date: date, amount: "1000", currency: "EUR", shares: "0")
    ], taxonomies: [Taxonomy(id: "asset", name: "Asset class", root: group)])
    doc.realEstate = [usd]
    let initial = try calculateOverview(doc, options: OverviewOptions(date: date))
    guard CombinedWealth.gaps(overview: initial, document: doc).contains(where: {
      $0.kind == .exchangeRate && $0.currencyPair == "USD/EUR" && $0.target == .property(usd.id, loan: false)
    }) else { throw CheckFailure(description: "Identify missing FX by property, date and currency pair") }
    doc.exchangeRates = [.init(date: date, baseCurrency: "USD", currency: "EUR", rate: "0.9")]
    let today = RealEstateSummary(document: doc, at: date, from: date)
    let tomorrow = RealEstateSummary(document: doc, at: "2026-11-01", from: date)
    guard today.equity == 90_000, tomorrow.equity == 0
    else { throw CheckFailure(description: "Convert the ownership share and exclude the property on the sale date") }
    let allocation = try calculateTaxonomyAllocation(doc, taxonomyId: "asset", options: OverviewOptions(date: date))
    guard allocation.items.first(where: { $0.id == "stocks" })?.actualValue == "250",
      allocation.unassignedValue == "750"
    else { throw CheckFailure(description: "Reconcile assigned assets and the explicit remainder") }
  }

  private static func checkCombinedWealth() throws {
    var document = PortfolioDocument()
    RealEstateExample.add(to: &document)
    let day = "2026-10-31"
    let from = "2026-10-01"
    var overview = try calculateOverview(document, options: OverviewOptions(date: day, from: from))
    overview.securitiesValue = "40000"
    overview.cashValue = "-2000"
    overview.totalValue = "38000"
    let mixed = CombinedWealth(overview: overview, document: document)
    guard mixed.financialAssets == 38_000, mixed.grossAssets == 588_000, mixed.netWorth == 429_600,
      mixed.propertiesHeld == 2, mixed.propertiesPlanned == 1
    else { throw CheckFailure(description: "Expected signed cash, confirmed property debt and excluded plans in net worth") }

    overview.cashValue = nil
    overview.totalValue = nil
    guard CombinedWealth(overview: overview, document: document).netWorth == nil
    else { throw CheckFailure(description: "Expected net worth to stay open when cash is unavailable") }

    let estateOnly = try calculateOverview(document, options: OverviewOptions(date: day, from: from))
    let history = try CombinedWealth.history(overview: estateOnly, document: document, from: from)
    guard history.contains(where: { $0.day == "2026-10-30" && $0.financialAssets == 0 }),
      history.last?.netWorth == 391_600
    else { throw CheckFailure(description: "Expected property history on dates without any portfolio bookings") }

    document.realEstate?.append(RealEstateProperty(name: "Awaiting valuation", debtFree: true))
    let incomplete = CombinedWealth(overview: estateOnly, document: document)
    guard incomplete.estate.value == nil, incomplete.grossAssets == nil, incomplete.netWorth == nil,
      incomplete.estate.debt == 158_400
    else { throw CheckFailure(description: "Expected missing property valuation to leave dependent totals open") }
  }

  @MainActor private static func checkConfirmedConstructionDrawdown() throws {
    let kfw = RealEstateEntry(kind: .loan, name: "Subsidized loan", day: "2026-09-01", planned: true,
      values: ["amount": "150000", "rate": "2.58"])
    let bank = RealEstateEntry(kind: .loan, name: "Bank loan", day: kfw.day, planned: true,
      values: ["amount": "280000", "rate": "4"])
    let first = RealEstateEntry(kind: .milestone, name: "First installment", day: "2026-11-01", planned: true,
      values: ["rate": "25"])
    let following = RealEstateEntry(kind: .milestone, name: "Second installment", day: "2027-04-01", planned: true,
      values: ["rate": "75"])
    let purchase = RealEstateEntry(kind: .acquisition, name: "Purchase", day: kfw.day, planned: true,
      values: ["amount": "430000", "fees": "0"])
    var draw = RealEstateEntry(kind: .draw, name: "First drawdown", day: "2026-09-25", planned: true,
      values: ["amount": "107500", "milestoneID": first.id.uuidString], relatedID: kfw.id)
    var property = RealEstateProperty(name: "New construction", status: .planning,
      entries: [purchase, kfw, bank, first, following, draw], constructionCompletionDay: "2027-09-01")
    let day = "2026-11-26"
    let document = PortfolioDocument()
    var combined = document
    combined.realEstate = [property]
    let plannedHistory = try CombinedWealthReport(document: combined, day: day).history(from: kfw.day)
    guard plannedHistory.points.allSatisfy({ $0.constructionDebtOnRecordedDate == nil }) else {
      throw CheckFailure(description: "The combined chart must not mark a planned draw")
    }
    let original = RealEstateProjection(property: property, document: document, at: day, horizon: 2)
    guard original.months.first?.plannedDrawdowns == 107_500 else {
      throw CheckFailure(description: "An unconfirmed drawdown must appear in the planned series")
    }

    draw.planned = false
    let confirmed = try RealEstateStore.normalize(draw, in: property, document: document)
    guard confirmed.id == draw.id, confirmed.relatedID == kfw.id, !confirmed.planned else {
      throw CheckFailure(description: "Confirm the existing drawdown and preserve the planned loan relationship")
    }
    property.entries[property.entries.count - 1] = confirmed
    combined.realEstate = [property]
    let recordedHistory = try CombinedWealthReport(document: combined, day: day).history(from: kfw.day)
    let markers = recordedHistory.points.filter { $0.constructionDebtOnRecordedDate != nil }
    guard markers.count == 1, markers.first?.day == draw.day,
      markers.first?.constructionDebtOnRecordedDate == 107_500 else {
      throw CheckFailure(description: "Only the confirmed balance change should have a construction debt marker")
    }
    let revised = RealEstateProjection(property: property, document: document, at: day, horizon: 2)
    let funded = revised.months.first { $0.end == "2026-11-30" }
    let baseline = RealEstateProjection(property: property, document: document, at: day, horizon: 2, useActual: false)
    guard revised.months.first?.drawdowns == 107_500, revised.months.first?.plannedDrawdowns == 0,
      revised.months.first?.loanBalances[kfw.id] == 107_500,
      funded?.purchasePayments == 107_500, funded?.plannedDrawdowns == 0,
      baseline.months.first(where: { $0.end == "2026-11-30" })?.plannedDrawdowns == 107_500 else {
      throw CheckFailure(description: "An actual advance funds the linked milestone once and preserves the plan-only comparison")
    }
    var closed = property
    closed.planningClosedThrough = "2026-10-31"
    closed.entries[0].values["fees"] = "23650"
    let historical = RealEstateProjection(property: closed, document: document, at: day, horizon: 2)
    guard let september = historical.months.first,
      september.scheduledPurchaseInstallments == 0, september.scheduledClosingCosts == 23_650,
      historical.months.first(where: { $0.end == "2026-11-30" })?.scheduledPurchaseInstallments == 107_500 else {
      throw CheckFailure(description: "The monthly funding report keeps scheduled installments and costs when booked figures replace the forecast")
    }
    property.entries[property.entries.count - 1].values["amount"] = "53750"
    let partial = RealEstateProjection(property: property, document: document, at: day, horizon: 2)
    guard partial.months.first(where: { $0.end == "2026-11-30" })?.plannedDrawdowns == 53_750 else {
      throw CheckFailure(description: "A partial advance leaves the unfunded share in the forecast")
    }

    draw.day = "2026-08-31"
    if case .success = Result(catching: { try RealEstateStore.normalize(draw, in: property, document: document) }) {
      throw CheckFailure(description: "A drawdown cannot predate its loan")
    }
  }

  @MainActor private static func checkConstructionInterestOnPlannedLoan() throws {
    let loan = RealEstateEntry(kind: .loan, name: "Subsidized loan", day: "2026-09-01", planned: true,
      values: ["amount": "150000"])
    let draw = RealEstateEntry(kind: .draw, name: "Confirmed advance", day: "2026-10-25",
      values: ["amount": "107500"], relatedID: loan.id)
    var property = RealEstateProperty(name: "Construction", status: .planning, entries: [loan, draw])
    let document = PortfolioDocument()
    let day = "2026-11-02"
    for (category, amount) in [("construction", "230"), ("commitment", "45")] {
      var draft = RealEstateEntry(kind: .constructionInterest, name: "Paid interest", day: day, planned: true,
        values: ["category": category, "amount": amount], relatedID: loan.id)
      draft.planned = false
      let entry = try RealEstateStore.normalize(draft, in: property, document: document)
      guard !entry.planned, entry.relatedID == loan.id else {
        throw CheckFailure(description: "Actual construction interest must retain its planned loan assignment")
      }
      property.entries.append(entry)
    }
    let interest = RealEstateCashTotals.financingPayments([property], from: "2026-11-01", through: day, in: document)
    guard property.entries.first?.planned == true, interest?.interest == 275, interest?.principal == 0,
      property.entries.filter({ $0.kind == .constructionInterest }).map({ $0.values["category"] }) == ["construction", "commitment"] else {
      throw CheckFailure(description: "Actual construction interest types must remain distinct from principal")
    }
    let repayment = RealEstateEntry(kind: .payment, name: "Repayment", day: day,
      values: ["amount": "100"], relatedID: loan.id)
    if case .success = Result(catching: { try RealEstateStore.normalize(repayment, in: property, document: document) }) {
      throw CheckFailure(description: "A principal repayment still requires a confirmed loan")
    }
  }

  private static func checkFinancingInterestTotals() throws {
    let subsidized = RealEstateEntry(kind: .loan, name: "Subsidized loan", day: "2026-09-01", planned: true)
    let bank = RealEstateEntry(kind: .loan, name: "Bank loan", day: "2026-09-01")
    let property = RealEstateProperty(name: "New construction", entries: [subsidized, bank,
      .init(kind: .constructionInterest, name: "September interest", day: "2026-09-30",
        values: ["amount": "54.25", "category": "construction"], relatedID: subsidized.id),
      .init(kind: .constructionInterest, name: "October interest", day: "2026-10-01",
        values: ["amount": "231", "category": "construction"], relatedID: subsidized.id),
      .init(kind: .constructionInterest, name: "Commitment interest", day: "2026-10-26",
        values: ["amount": "35", "category": "commitment"], relatedID: subsidized.id),
      .init(kind: .constructionInterest, name: "Future interest", day: "2026-10-27",
        values: ["amount": "50"], relatedID: subsidized.id),
      .init(kind: .constructionInterest, name: "Planned interest", day: "2026-10-20", planned: true,
        values: ["amount": "70"], relatedID: subsidized.id),
      .init(kind: .draw, name: "Drawdown", day: "2026-10-02", values: ["amount": "107500"], relatedID: subsidized.id),
      .init(kind: .payment, name: "Bank instalment", day: "2026-10-20",
        values: ["amount": "120", "interest": "65", "fees": "5"], relatedID: bank.id)
    ])
    let document = PortfolioDocument()
    let end = "2026-10-26"
    let month = RealEstateCashTotals.financingPayments([property], from: "2026-10-01", through: end, in: document)
    let loan = RealEstateCashTotals.financingPayments([property], through: end, loanID: subsidized.id, in: document)
    guard month?.interest == 331, month?.principal == 120, month?.expenses == 5, month?.drawdowns == nil,
      loan?.interest == Decimal(32_025) / 100, loan?.principal == 0 else {
      throw CheckFailure(description: "Expected actual interest in the month and against its associated loan to date")
    }
  }

  private static func checkFinancingBalances() throws {
    let kfw = RealEstateEntry(kind: .loan, name: "Subsidized loan", day: "2026-09-01", values: ["amount": "150000"])
    let bank = RealEstateEntry(kind: .loan, name: "Bank loan", day: kfw.day, values: ["amount": "280000"])
    let draw = RealEstateEntry(kind: .draw, name: "Drawdown", day: "2026-09-25",
      values: ["amount": "107500"], relatedID: kfw.id)
    let startBalance = RealEstateEntry(kind: .balance, name: "Statement", day: draw.day,
      values: ["amount": "107500"], relatedID: kfw.id)
    var property = RealEstateProperty(name: "New construction", status: .planning, entries: [kfw, bank, draw, startBalance,
      .init(kind: .draw, name: "Planned draw", day: "2026-11-01", planned: true,
        values: ["amount": "50000"], relatedID: bank.id),
      .init(kind: .draw, name: "Later draw", day: "2026-12-07", values: ["amount": "8000"], relatedID: bank.id)
    ])
    let day = "2026-11-26"
    let document = PortfolioDocument()
    let partial = RealEstateFinancingReport(properties: [property], document: document, at: day)
    guard partial.commitments == 430_000, partial.remainingCredit == 322_500,
      partial.current.total == nil, partial.current.confirmedSubtotal == 107_500,
      partial.current.byLoan == [kfw.id: 107_500], partial.missingBalances.map(\.id) == [bank.id],
      partial.history.contains(where: { $0.day == draw.day && $0.byLoan[kfw.id] == 107_500 && $0.total == nil }) else {
      throw CheckFailure(description: "A missing bank balance cannot hide the confirmed subsidized balance or count a future draw")
    }

    property.entries.append(.init(kind: .balance, name: "Bank statement", day: "2026-11-01",
      values: ["amount": "0"], relatedID: bank.id))
    property.entries.append(.init(kind: .payment, name: "Principal repayment", day: "2026-11-20",
      values: ["amount": "750", "interest": "200"], relatedID: kfw.id))
    let complete = RealEstateFinancingReport(properties: [property], document: document, at: day)
    guard complete.current.total == 106_750, complete.current.byLoan[bank.id] == 0,
      complete.missingBalances.isEmpty, complete.remainingCredit == 322_500,
      complete.history.first(where: { $0.day == "2026-11-01" })?.total == 107_500 else {
      throw CheckFailure(description: "A zero balance completes the total and repayments do not restore unused credit")
    }
    let kfwContract = EstateLoanContract(owner: property, loan: kfw, at: day, in: document, fixedRateEnd: nil)
    let bankContract = EstateLoanContract(owner: property, loan: bank, at: day, in: document, fixedRateEnd: nil)
    guard let share = kfwContract.drawnShare, abs(share - 107_500.0 / 150_000) < 0.000_001,
      bankContract.drawnShare == 0 else {
      throw CheckFailure(description: "The contract meter shows recorded draws and ignores planned draws and later repayments")
    }

    var legacy = property
    legacy.entries.removeAll { $0.id == draw.id }
    let statementOnly = RealEstateFinancingReport(properties: [legacy], document: document, at: day)
    let legacyContract = EstateLoanContract(owner: legacy, loan: kfw, at: day, in: document, fixedRateEnd: nil)
    guard statementOnly.remainingCredit == nil, statementOnly.current.total == 106_750,
      legacyContract.drawnShare == nil else {
      throw CheckFailure(description: "A legacy statement without draw history cannot establish the unused credit")
    }

    var tracked = property
    tracked.entries.removeAll { $0.kind == .balance }
    for index in tracked.entries.indices where tracked.entries[index].kind == .loan {
      tracked.entries[index].tracksLoanFromStart = true
    }
    let computed = RealEstateFinancingReport(properties: [tracked], document: document, at: day)
    guard computed.current.byLoan == [kfw.id: 106_750, bank.id: 0], computed.current.total == 106_750,
      computed.remainingCredit == 322_500, computed.missingBalances.isEmpty,
      computed.history.first(where: { $0.day == kfw.day })?.total == 0,
      tracked.debt(at: day, in: document) == 106_750 else {
      throw CheckFailure(description: "An undrawn loan starts at zero and draws and principal update all views without a statement")
    }
    tracked.constructionCompletionDay = "2027-09-01"
    let firstDraw = RealEstateProjection(property: tracked, document: document, at: draw.day, horizon: 2)
    guard firstDraw.months.first?.loanBalances[kfw.id] == 107_500,
      firstDraw.months.first?.loanBalances[bank.id] == 0 else {
      throw CheckFailure(description: "A tracked loan projection also starts at zero and picks up the first confirmed draw")
    }

    property.entries.append(.init(kind: .payment, name: "Broken link", day: day,
      values: ["amount": "100"], relatedID: kfw.id, transactionID: "missing"))
    let incomplete = RealEstateFinancingReport(properties: [property], document: document, at: day)
    guard incomplete.current.total == nil, incomplete.current.byLoan == [bank.id: 0],
      incomplete.missingBalances.map(\.id) == [kfw.id],
      incomplete.history.first(where: { $0.day == "2026-11-20" })?.total == 106_750 else {
      throw CheckFailure(description: "A broken transaction link interrupts only the affected series from its own date")
    }
  }

  private static func checkHoldingsHistory() throws {
    let loan = RealEstateEntry(kind: .loan, name: "Loan", day: "2026-10-01")
    let holding = RealEstateProperty(name: "Foreign property", currency: "USD", sharePercent: "50", status: .sold, entries: [
      .init(kind: .acquisition, name: "Purchase", day: "2026-10-01"), loan,
      .init(kind: .valuation, name: "Valuation", day: "2026-10-01", values: ["amount": "350000"]),
      .init(kind: .balance, name: "Statement", day: "2026-10-01", values: ["amount": "100000"], relatedID: loan.id),
      .init(kind: .draw, name: "Included in statement", day: "2026-10-01",
        values: ["amount": "100000"], relatedID: loan.id, transactionID: "superseded"),
      .init(kind: .payment, name: "Broken link", day: "2026-10-03",
        values: ["amount": "2000"], relatedID: loan.id, transactionID: "missing"),
      .init(kind: .balance, name: "New statement", day: "2026-10-04", values: ["amount": "98000"], relatedID: loan.id),
      .init(kind: .payment, name: "Linked payment", day: "2026-10-05",
        values: ["amount": "3000"], relatedID: loan.id, transactionID: "payment"),
      .init(kind: .valuation, name: "Forecast", day: "2026-10-06", planned: true, values: ["amount": "999999"]),
      .init(kind: .sale, name: "Sale", day: "2026-10-08")
    ])
    var document = PortfolioDocument()
    document.realEstate = [holding]
    document.exchangeRates = [.init(date: "2026-10-02", baseCurrency: "USD", currency: "EUR", rate: "0.9")]
    document.transactions = [.init(id: "payment", ownerType: "account", ownerId: "cash", type: "REMOVAL",
      date: "2026-10-05", amount: "3000", currency: "USD", shares: "0")]
    let history = try RealEstateHoldingsHistory(document: document, through: "2026-10-08", from: "2026-10-02")
    guard history.points.allSatisfy({ point in
      let reference = RealEstateSummary(document: document, at: point.day, from: point.day)
      return point.value == reference.value && point.debt == reference.debt && point.equity == reference.equity
    }), history.points.first?.debt == 45_000, history.points.last?.value == 0,
      history.points.first(where: { $0.day == "2026-10-03" })?.debt == nil,
      history.points.first(where: { $0.day == "2026-10-05" })?.debt == 42_750 else {
      throw CheckFailure(description: "Indexed history must preserve date cutoffs, missing links, confirmed statements, FX and sale")
    }
    let values = try RealEstateHoldingsHistory(document: document, through: "2026-10-08", from: nil, valueOnly: true)
    guard values.points.first?.value == nil, values.points.allSatisfy({ $0.debt == nil }),
      values.points.first(where: { $0.day == "2026-10-04" })?.value == 157_500 else {
      throw CheckFailure(description: "The valuation chart must preserve FX gaps and avoid debt work")
    }
  }

  @MainActor private static func checkReportLoading() async throws {
    let loader = EstateReportLoader<Int, Int>(capacity: 2)
    let first = DocumentStamp(identity: UUID(), revision: 1)
    await loader.load(1, document: first, interval: "Test cache") { 10 }
    await loader.load(2, document: first, interval: "Test cache") { 20 }
    await loader.load(1, document: first, interval: "Test cache") { 99 }
    await loader.load(3, document: first, interval: "Test cache") { 30 }
    guard loader.phase(for: 1).value == 10, loader.phase(for: 2).isLoading, loader.phase(for: 3).value == 30 else {
      throw CheckFailure(description: "Report loading must reuse current results and evict the least recently used entry")
    }

    let next = DocumentStamp(identity: first.identity, revision: 2)
    await loader.load(4, document: next, interval: "Test revision") { 40 }
    guard loader.phase(for: 1).isLoading, loader.phase(for: 4).value == 40 else {
      throw CheckFailure(description: "A document revision must invalidate its previous cached reports")
    }

    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let obsolete = Task {
      await loader.load(5, document: next, interval: "Test superseded request") {
        started.signal()
        _ = release.wait(timeout: .now() + 5)
        return 50
      }
    }
    let didStart = await withCheckedContinuation { continuation in
      DispatchQueue.global().async {
        continuation.resume(returning: started.wait(timeout: .now() + 5) == .success)
      }
    }
    let other = DocumentStamp(identity: UUID(), revision: next.revision)
    await loader.load(6, document: other, interval: "Test document switch") { 60 }
    obsolete.cancel()
    release.signal()
    await obsolete.value
    guard didStart, loader.phase(for: 4).isLoading, loader.phase(for: 5).isLoading,
      loader.phase(for: 6).value == 60 else {
      throw CheckFailure(description: "Canceled reports cannot publish into a different portfolio with the same revision")
    }
    await loader.load(7, document: other, interval: "Test failed request") {
      throw CheckFailure(description: "Controlled report failure")
    }
    guard !loader.phase(for: 7).isLoading, loader.phase(for: 7).error != nil, loader.phase(for: 6).value == 60 else {
      throw CheckFailure(description: "A failed report ends loading and leaves neighboring cached results available")
    }

    let chart = EstateReportLoader<Int, [Int]>()
    guard chart.phase(for: 1).isLoading, loader.phase(for: 6).value == 60 else {
      throw CheckFailure(description: "A pending chart must leave completed data available")
    }
    await chart.load(1, document: other, interval: "Test empty chart") { [] }
    guard chart.phase(for: 1).value == [], !chart.phase(for: 1).isLoading,
      chart.phase(for: 1).error == nil, loader.phase(for: 6).value == 60 else {
      throw CheckFailure(description: "An empty chart result must replace its loading state without clearing completed data")
    }
  }

  private static func checkCombinedReportWithHistoricalFXGap() throws {
    let first = "2026-10-25"
    let end = "2026-10-31"
    var document = PortfolioDocument()
    document.accounts = [Account(id: "cash", name: "Cash", currency: "EUR")]
    document.transactions = [.init(id: "funding", ownerType: "account", ownerId: "cash", type: "DEPOSIT",
      date: first, amount: "10000", currency: "EUR", shares: "0")]
    let property = RealEstateProperty(name: "Foreign property", currency: "USD", debtFree: true, entries: [
      .init(kind: .valuation, name: "Appraisal", day: first, values: ["amount": "100000"])
    ])
    document.realEstate = [property]
    document.exchangeRates = [
      .init(date: "2026-10-27", baseCurrency: "USD", currency: "EUR", rate: "0.8"),
      .init(date: end, baseCurrency: "USD", currency: "EUR", rate: "0.9")
    ]
    document.taxonomies = [Taxonomy(id: "assets", name: "Assets",
      root: Classification(id: "root", name: "Assets", children: [
        Classification(id: "savings", name: "Savings", assignments: [.init(vehicleId: "cash", weight: "6000")])
      ]))]

    let report = try CombinedWealthReport(document: document, day: end)
    guard report.wealth.netWorth == 100_000, report.wealth.estate.debt == 0, report.gaps.isEmpty else {
      throw CheckFailure(description: "Current wealth must be available without a complete historical valuation")
    }
    let history = try report.history(from: first)
    let overview = try calculateOverview(document, options: OverviewOptions(date: end, from: first))
    let expected = try CombinedWealth.history(overview: overview, document: document, from: first)
    guard history.points == expected, history.points.first?.netWorth == nil,
      history.points.first(where: { $0.day == "2026-10-30" })?.netWorth == 90_000,
      history.points.last?.netWorth == report.wealth.netWorth,
      history.gaps.contains(where: { $0.day == "2026-10-26" && $0.currencyPair == "USD/EUR" &&
        $0.target == .property(property.id, loan: false) }) else {
      throw CheckFailure(description: "The reused FX index must preserve the daily values and historical gap")
    }
    let shorterHistory = try report.history(from: "2026-10-27")
    let allocation = try report.classification("assets")
    guard shorterHistory.gaps.isEmpty, shorterHistory.points.last?.netWorth == report.wealth.netWorth,
      allocation.items.first(where: { $0.id == "savings" })?.actualValue == "6000",
      allocation.unassignedValue == "4000" else {
      throw CheckFailure(description: "A period or classification change must preserve the shared current valuation")
    }
  }

  private static func checkWorkbookUpdate() throws {
    var target = try RealEstateExample.workbook()
    var updated = try RealEstateExample.workbook(updated: true)
    guard let loan = target.entries.firstIndex(where: { $0.values["workbookKey"] == "bank" }),
      let updatedLoan = updated.entries.firstIndex(where: { $0.values["workbookKey"] == "bank" }),
      !target.entries.contains(where: { $0.kind == .annualPlan }),
      target.sourceSheets?.contains(where: { $0.id == "Jahres-Cashflow" }) == true
    else { throw CheckFailure(description: "Keep source worksheets without creating planning records") }

    target.entries[loan].planned = false
    let confirmed = target.entries[loan]
    let balance = RealEstateEntry(kind: .balance, name: "Statement", day: "2026-10-31",
      values: ["amount": "230000"], relatedID: confirmed.id)
    let archived = RealEstateEntry(kind: .annualPlan, name: "Old forecast", day: "2028-12-31",
      planned: true, values: ["amount": "650", "workbookKey": "annual-2028"])
    target.entries += [balance, archived]
    updated.entries[updatedLoan].values["amount"] = "280000"
    let result = EstateWorkbookUpdate(incoming: updated, target: target).property
    guard result.id == target.id, result.entries.contains(confirmed), result.entries.contains(balance),
      result.entries.contains(archived), result.entries.filter({ $0.kind == .loan }).count == 2,
      result.sourceSheets == updated.sourceSheets
    else { throw CheckFailure(description: "Expected the refresh to keep confirmed entries, archived plans and record IDs") }

    let archiveOnly = EstateWorkbookUpdate(incoming: updated, target: target, includeMapped: false).property
    guard archiveOnly.entries == target.entries, archiveOnly.sourceSheets == updated.sourceSheets
    else { throw CheckFailure(description: "Expected source-only refresh to preserve all records") }
  }

  private static func checkCashFlowBasis() throws {
    let property = RealEstateProperty(name: "Co-owned property", sharePercent: "50", entries: [
      .init(kind: .rent, name: "Rent", day: "2026-01-01", values: ["amount": "100"]),
      .init(kind: .payment, name: "Repayment", day: "2026-01-02", values: ["amount": "20", "interest": "10"]),
      .init(kind: .draw, name: "Loan proceeds", day: "2026-01-02", values: ["amount": "150"]),
      .init(kind: .rent, name: "Forecast rent", day: "2026-01-03", planned: true, values: ["amount": "225"])
    ])
    let document = PortfolioDocument()
    let movements = property.entries.map { RealEstateMovement(entry: $0, property: property) }
    let total = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 4)["2026"] ?? nil
    let drawOnly = RealEstateCashTotals.aggregate(movements.filter { $0.entry.kind == .draw },
      in: document, bucketLength: 4)["2026"] ?? nil
    guard property.cashFlow(from: "2026-01-01", through: "2026-12-31", in: document) == 35,
      total?.income == 50, total?.net == 35, total?.drawdowns == 75,
      drawOnly?.drawdowns == 75, drawOnly?.hasOperatingPayments == false
    else { throw CheckFailure(description: "Expected drawdowns to appear separately from operating income and cash flow") }
  }

  private static func checkWorkbookSourceAndMetadata() throws {
    let incoming = try RealEstateExample.workbook()
    var legacy = incoming
    for index in legacy.entries.indices { legacy.entries[index].values["workbookKey"] = nil }
    let metadata = EstateWorkbookUpdate(incoming: incoming, target: legacy)
    let changed = EstateWorkbookUpdate(incoming: try RealEstateExample.workbook(updated: true), target: legacy)
    guard metadata.businessChangeCount == 0, metadata.metadataOnlyCount == legacy.entries.count,
      changed.businessChangeCount == 0,
      changed.property.sourceSheets != legacy.sourceSheets,
      Set(metadata.property.entries.map(\.id)) == Set(legacy.entries.map(\.id))
    else { throw CheckFailure(description: "Template identifiers and unmapped sheet changes stay out of the record diff") }
  }

  private static func checkEffectiveStatus() throws {
    let unit = RealEstateEntry(kind: .unit, name: "Future unit", day: "2027-09-01",
      values: ["use": "owner", "floor": "Second floor"])
    var lease = RealEstateEntry(kind: .lease, name: "Future lease", day: unit.day,
      values: ["until": "2027-10-31"], relatedID: unit.id)
    var property = RealEstateProperty(name: "Property", entries: [unit, lease])
    let startsLater = "2026-11-26"
    guard lease.effectiveStatus(at: startsLater) == .upcoming, property.unitUse(unit, at: startsLater) == "upcoming",
      lease.effectiveStatus(at: unit.day) == .active, property.unitUse(unit, at: unit.day) == "rented",
      lease.effectiveStatus(at: "2027-10-31") == .active, lease.effectiveStatus(at: "2027-11-01") == .ended,
      property.unitUse(unit, at: "2027-11-01") == "owner"
    else { throw CheckFailure(description: "Expected future contracts and units to become active on their effective date") }
    lease.planned = true
    property.entries = [unit, lease]
    guard lease.effectiveStatus(at: unit.day) == .planned, property.unitUse(unit, at: unit.day) == "owner" else {
      throw CheckFailure(description: "Expected draft leases to remain planned")
    }
    let edited = try RealEstateStore.normalize(unit, in: property, document: PortfolioDocument())
    guard edited.values["floor"] == "Second floor" else {
      throw CheckFailure(description: "Editing a unit preserves its previously recorded floor")
    }
  }
}

