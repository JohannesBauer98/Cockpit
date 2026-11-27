import Foundation
import AppContracts
import FeatureRealEstate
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
    try checkWorkbookSourceAndMetadata()
    try checkCashFlowBasis()
    try checkEffectiveStatus()
    try checkCombinedWealth()
    try checkCombinedReportWithHistoricalFXGap()
    try checkActivationAndBackup(in: folder)
    try checkWorkbookActual()
    try checkOwnershipSaleAndClassification()
    try checkNativeProjection(in: folder)
    try checkAnnualCashFlow()
    try checkAnnualCashFlowPeriods()
    try checkReleaseRealEstateWorkflows(in: folder)
    try checkInstallmentPaymentFunding()
    try checkMixedPropertyPortfolio()
    try checkConfirmedConstructionDrawdown()
    try checkConstructionInterestOnPlannedLoan()
    try checkFinancingInterestTotals()
    try checkFinancingBalances()
    try checkHoldingsHistory()
    try await checkReportLoading()
    try checkPlanningPresentation()
    try checkPlanningChecklist()
    try checkPlanningInputDrafts()
    try checkWorkbookDepreciation()
    try checkCapitalTimingAndSale()
    try checkEditorValidation()
    if let workbook = ProcessInfo.processInfo.environment["COCKPIT_LUMA9_WORKBOOK"] {
      try checkLocalWorkbook(at: workbook, in: folder)
      count += 9
    }
    count += 94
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
    let closure = RealEstateClosingReview(property: rental, from: "2026-01-01", through: "2026-02-28", in: document)
    let report = RealEstateAnnualCashFlow(property: rental, document: document, at: tax.day, recordedOnly: true)
    let book = report.years.first
    let movements = rental.entries.map { RealEstateMovement(entry: $0, property: rental) }
    let years = RealEstateCashTotals.aggregate(movements, in: document, bucketLength: 4, includeReserves: true)
    guard closure.emptyMonths == ["2026-01"], closure.unpaidRents == 1, closure.brokenLinks.isEmpty,
      book?.beforeTax == 250, book?.bookedTax(.paymentYear) == nil, book?.afterBookedTax(.taxYear) == 180,
      report.years.last?.bookedTax(.paymentYear) == -70,
      estateCashFlowCSV(years, currency: "EUR").contains("\"2026\",\"EUR\",\"275\",\"0\",\"0\",\"0\",\"\",\"-25\",\"275\",\"250\"") else {
      throw CheckFailure(description: "Closing checks, actual tax timing and cash-flow export must reconcile")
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


  private static func checkNativeProjection(in folder: URL) throws {
    let loan = RealEstateEntry(kind: .loan, name: "Fixed loan", day: "2026-01-01", planned: true,
      values: ["amount": "120000", "rate": "6", "monthly": "1000", "fixedYears": "1"])
    var property = RealEstateProperty(name: "Planning example", status: .planning, entries: [
      .init(kind: .acquisition, name: "Purchase", day: "2026-01-01", planned: true,
        values: ["amount": "120000", "fees": "2000"]),
      loan,
      .init(kind: .rentPlan, name: "Rent", day: "2026-01-01", planned: true,
        values: ["amount": "900", "vacancy": "10", "operatingAnnual": "600", "reservesAnnual": "120"]),
      .init(kind: .capital, name: "Equity", day: "2026-01-01", planned: true, values: ["amount": "3000"])
    ])
    var document = PortfolioDocument()
    let plan = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2, useActual: false)
    guard let first = plan.months.first, first.rent == 810, first.interest == 600, first.principal == 400,
      first.operatingCash == -250, first.debt == 119_600, first.drawdowns == 120_000,
      first.loanCashFlow[loan.id]?.interest == 600, first.loanCashFlow[loan.id]?.principal == 400,
      first.purchasePayments == 122_000, first.liquidity == -2_250,
      plan.purchaseFundingBuffer == 1_000, plan.years.first?.debt == parse("115065.78"),
      plan.years.last?.debt == nil,
      plan.issues.contains(.refinancing(loan.id, "2026-12-31"))
    else { throw CheckFailure(description: "Expected the native monthly annuity, rent and open refinancing to reconcile") }

    property.planningBaseline = RealEstatePlanningBaseline(approvedOn: "2026-01-01", plan: plan)
    property.entries[2].values["amount"] = "1000"
    let revised = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2)
    property.entries.append(.init(kind: .rent, name: "January rent", day: "2026-01-07", values: ["amount": "950"]))
    property.planningClosedThrough = "2026-01-31"
    let comparison = RealEstatePlanActual(property: property, document: document, months: revised.months,
      from: "2026-01-01", through: "2026-01-31")
    let mixed = RealEstateProjection(property: property, document: document, at: "2026-02-28", horizon: 2)
    guard revised.months.first?.rent == 900, comparison.plan[.rent] == 810, comparison.actual?[.rent] == 950,
      mixed.months.first?.rent == 950, mixed.months[1].rent == 900,
      mixed.months.first?.isRecorded == true, mixed.months[1].isRecorded == false
    else { throw CheckFailure(description: "Expected an independent approved plan and actual-to-forecast transition") }

    property.entries.append(.init(kind: .refinance, name: "Refinance", day: "2027-01-01", planned: true,
      values: ["amount": "115065.78", "rate": "4", "monthly": "1200", "fixedYears": "10"], relatedID: loan.id))
    let financed = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2)
    guard financed.years.last?.debt != nil,
      !financed.issues.contains(.refinancing(loan.id, "2026-12-31"))
    else { throw CheckFailure(description: "Dated refinancing should extend the loan forecast") }
    document.realEstate = [property]
    let url = folder.appendingPathComponent("native-plan.sqlite")
    let store = try PortfolioStore.createNew(url)
    try store.save(document, name: "Native plan")
    guard try PortfolioStore.openExisting(url).snapshot().document.realEstate == [property]
    else { throw CheckFailure(description: "The approved comparison and month close must survive a reopen") }
  }

  private static func checkPlanningPresentation() throws {
    let gap = EstateCashBasis.compare.values(before: -100, after: nil)
    let postTax = EstateCashBasis.after.values(before: -100, after: 50)
    guard gap.map(\.1) == [-100, nil], postTax.map(\.1) == [50] else {
      throw CheckFailure(description: "Cash flow basis must preserve unavailable estimates and the correct sign")
    }
    let date = Date(timeIntervalSinceReferenceDate: 0)
    let first = estateBarInterval(at: date, interval: 1_000, index: 0, count: 2)
    let second = estateBarInterval(at: date, interval: 1_000, index: 1, count: 2)
    let lone = estateBarInterval(at: date, interval: 1_000, index: 0, count: 1)
    guard first.upperBound < date, second.lowerBound > date, lone.contains(date),
      first.lowerBound.timeIntervalSince(date) > -500, second.upperBound.timeIntervalSince(date) < 500 else {
      throw CheckFailure(description: "Monthly and annual bars must retain a visible width and separate adjacent series")
    }
  }

  private static func checkPlanningChecklist() throws {
    let day = "2026-10-01"
    var property = RealEstateProperty(name: "New project", status: .planning)
    guard RealEstatePlanningTab.allCases.first == .inputs,
      EstateInputSection.allCases.count == 6,
      EstateInputSection.allCases.allSatisfy({ $0.status(in: property, day: day) == .open })
    else { throw CheckFailure(description: "New construction should open on six empty setup steps") }

    property.status = .owned
    property.debtFree = true
    property.entries = [
      .init(kind: .acquisition, name: "Purchase", day: day, values: ["amount": "250000"]),
      .init(kind: .capital, name: "No initial contribution", day: day, values: ["amount": "0"]),
      .init(kind: .tax, name: "Imported assumptions", day: day, values: ["rate": "30"])
    ]
    guard EstateInputSection.acquisition.status(in: property, day: day) == .recorded,
      EstateInputSection.equity.status(in: property, day: day) == .recorded,
      EstateInputSection.tax.status(in: property, day: day) == .partial,
      EstateInputSection.loans.status(in: property, day: day) == .notRequired,
      EstateInputSection.construction.status(in: property, day: day) == .notRequired
    else { throw CheckFailure(description: "Distinguish entered zero, optional sections and unreviewed tax") }

    let loan = RealEstateEntry(kind: .loan, name: "First loan", day: day,
      values: ["amount": "100000", "rate": "0", "monthly": "500"])
    property.entries.append(loan)
    guard EstateInputSection.loans.status(in: property, day: day) == .recorded
    else { throw CheckFailure(description: "Entered interest-free loan terms should count as recorded") }
    property.entries.append(.init(kind: .loan, name: "Second loan", day: day, values: ["amount": "75000"]))
    guard EstateInputSection.loans.status(in: property, day: day) == .partial
    else { throw CheckFailure(description: "A second loan with missing terms keeps financing open") }
  }

  @MainActor private static func checkPlanningInputDrafts() throws {
    let day = "2026-09-01"
    let document = PortfolioDocument()
    let purchase = RealEstateEntry(kind: .acquisition, name: "Apartment", day: day, planned: true,
      values: ["unitPrice": "190000", "parkingPrice": "10000", "amount": "200000", "workbookKey": "purchase"])
    let rent = RealEstateEntry(kind: .rentPlan, name: "Rent", day: "2027-09-01", planned: true,
      values: ["amount": "800", "workbookKey": "rent"])
    let property = RealEstateProperty(name: "Project", status: .planning, entries: [purchase, rent],
      constructionCompletionDay: rent.day)
    var acquisition = EstateSetupDraft(.acquisition, property: property, day: day)
    acquisition.rows[0].values["unitPrice"] = "200000,50"
    acquisition.rows[0].values["completion"] = "2027-10-01"
    let updated = try acquisition.applying(to: property, document: document, day: day)
    guard updated.entries[0].id == purchase.id, updated.entries[0].number("amount") == Decimal(210000.5),
      updated.entries[0].values["completion"] == nil, updated.entries[0].values["workbookKey"] == "purchase",
      updated.constructionCompletionDay == "2027-10-01", updated.entries[1].day == updated.constructionCompletionDay
    else { throw CheckFailure(description: "Inline purchase edits must preserve identity and shift linked rental dates") }

    var construction = EstateSetupDraft(.construction, property: property, day: day)
    construction.rows[0].values["rate"] = "30"
    var scheduled = try construction.applying(to: updated, document: document, day: day)
    guard scheduled.entries.first == updated.entries.first,
      EstateInputSection.construction.status(in: scheduled, day: day) == .partial
    else { throw CheckFailure(description: "Saving a partial schedule must retain intervening acquisition changes") }
    if case .success = Result(catching: { try construction.applying(to: scheduled, document: document, day: day) }) {
      throw CheckFailure(description: "Stale section drafts must not overwrite newer records")
    }
    var remainder = EstateSetupDraft(.construction, property: scheduled, day: day)
    remainder.rows.append(.init(kind: .milestone, name: "Handover", day: "2027-10-01", planned: true,
      values: ["rate": "71"]))
    if case .success = Result(catching: { try remainder.applying(to: scheduled, document: document, day: day) }) {
      throw CheckFailure(description: "Combined installments above the purchase price require correction")
    }
    remainder.rows[1].values["rate"] = "70"
    scheduled = try remainder.applying(to: scheduled, document: document, day: day)
    guard EstateInputSection.construction.status(in: scheduled, day: day) == .recorded else {
      throw CheckFailure(description: "The final installment should complete the schedule")
    }
  }

  private static func checkWorkbookDepreciation() throws {
    var tax = RealEstateEntry(kind: .tax, name: "Test dwelling", day: "2026-09-01",
      values: ["depreciationBasis": "300000", "depreciationArea": "60", "parkingBasis": "25000"])
    let initial: [RealEstateWorkbookDepreciation: Decimal] = [
      .linear3: 9500, .declining5: 15500, .linear3Special: 21500, .declining5Special: 27500
    ]
    for (method, expected) in initial {
      method.apply(to: &tax)
      guard method.annual(tax, offset: 0)?.total == expected,
        method.annual(tax, offset: 1)?.parking == 500,
        method.annual(tax, offset: 3)?.special == (method.special ? 12000 : 0),
        method.annual(tax, offset: 4)?.special == 0
      else { throw CheckFailure(description: "Keep the building, parking and capped four-year supplement separate") }
    }
    guard RealEstateWorkbookDepreciation.declining5Special.annual(tax, offset: 1)?.building == 14250 else {
      throw CheckFailure(description: "The workbook declining basis uses prior regular depreciation only")
    }
    RealEstateWorkbookDepreciation.linear3.apply(to: &tax)
    guard tax.number("specialBasis") == nil, tax.number("specialRate") == nil, tax.number("specialYears") == nil else {
      throw CheckFailure(description: "A regular-only method must remove previously active special terms")
    }
  }

  private static func checkAnnualCashFlowPeriods() throws {
    let start = "2026-01-01"
    let loan = RealEstateEntry(kind: .loan, name: "Long-term loan", day: start, planned: true,
      values: ["amount": "48000", "rate": "0", "monthly": "100"])
    let draw = RealEstateEntry(kind: .draw, name: "Opening disbursement", day: start, planned: true,
      values: ["amount": "48000"], relatedID: loan.id)
    let document = PortfolioDocument()
    var property = RealEstateProperty(name: "Financed property", status: .planning, entries: [loan, draw])
    let forecast = RealEstateAnnualCashFlow(property: property, document: document, at: start)
    guard forecast.years.count == 40, forecast.years.first?.id == "2026",
      forecast.payoffMonth == "2065-12-31", forecast.years.last?.id == "2065", forecast.years.last?.plan.debt == 0
    else { throw CheckFailure(description: "Annual cash flow must include the final repayment even beyond the standard horizon") }

    property.entries[0].values["amount"] = "700"
    property.entries[1].values["amount"] = "300"
    property.entries.append(.init(kind: .draw, name: "Later disbursement", day: "2031-01-01", planned: true,
      values: ["amount": "400"], relatedID: loan.id))
    let staggered = RealEstateAnnualCashFlow(property: property, document: document, at: start)
    guard staggered.years.first?.plan.debt == 0, staggered.payoffMonth == "2031-04-30",
      staggered.years.last?.plan.months.count == 12
    else { throw CheckFailure(description: "An interim zero must not cut off later disbursements, and the payoff year remains complete") }

    property.entries[0].values["fixedUntil"] = "2026-01-31"
    let unresolved = RealEstateAnnualCashFlow(property: property, document: document, at: start)
    guard unresolved.payoffMonth == nil, unresolved.years.count == 34, unresolved.years.last?.plan.debt == nil
    else { throw CheckFailure(description: "Do not infer a payoff date when refinancing is unresolved") }

    let cutOff = "2026-11-26"
    let rental = RealEstateProperty(name: "Recorded history", debtFree: true, entries: [
      .init(kind: .rent, name: "First recorded rent", day: "2014-06-01", values: ["amount": "700"]),
      .init(kind: .rent, name: "Latest recorded rent", day: "2026-11-01", values: ["amount": "720"]),
      .init(kind: .rent, name: "Future rent", day: "2026-12-01", values: ["amount": "720"])
    ])
    let history = RealEstateAnnualCashFlow(property: rental, document: document, at: cutOff, recordedOnly: true)
    guard history.years.count == 13, history.years.first?.id == "2014", history.years.last?.plan.end == cutOff,
      history.years.last?.rent == 720, history.payoffMonth == nil
    else { throw CheckFailure(description: "Show recorded payments across the complete history through the requested cutoff") }
  }

  private static func checkAnnualCashFlow() throws {
    var document = PortfolioDocument()
    let rent = RealEstateEntry(kind: .rentPlan, name: "Projected rent", day: "2026-01-01", planned: true,
      values: ["amount": "1000", "vacancy": "10", "operatingAnnual": "1200", "recoverableAnnual": "2400",
        "reservesAnnual": "600"])
    let tax = RealEstateEntry(kind: .tax, name: "Tax estimate", day: "2026-01-01", planned: true,
      values: ["taxReviewed": "yes", "rate": "25", "depreciationBasis": "12000", "depreciationMode": "linear",
        "depreciationRate": "10", "depreciationStart": "2026-01-01", "taxMonth": "7"])
    let planned = RealEstateProperty(name: "Native plan", debtFree: true, entries: [rent, tax])
    let report = RealEstateAnnualCashFlow(property: planned, document: document, at: "2026-12-31", horizon: 2)
    guard let first = report.years.first, let second = report.years.last,
      first.id == "2026", second.id == "2027", first.grossRent == 12_000, first.vacancyLoss == 1_200,
      first.rent == 10_800, first.recoveries == 2_160, first.operatingCosts == 1_440,
      first.grossOperatingCosts == 3_600, first.reserves == 600, first.beforeTax == 8_760,
      first.plan.taxableIncome == 8_160, first.taxEffect(.taxYear) == -2_040,
      first.taxEffect(.paymentYear) == 0, second.taxEffect(.paymentYear) == -2_040,
      first.afterTax(.taxYear) == 6_720, second.afterTax(.paymentYear) == 6_720,
      second.cumulative(.paymentYear) == 15_480, second.cumulative(.taxYear) == 13_440
    else { throw CheckFailure(description: "Native annual figures must reconcile to the months and preserve both tax dates") }

    let lease = RealEstateEntry(kind: .lease, name: "Lease", day: "2026-10-01", values: ["amount": "500"])
    let leaseOnly = RealEstateProperty(name: "Lease and no imported source", debtFree: true, entries: [lease])
    let leaseReport = RealEstateAnnualCashFlow(property: leaseOnly, document: document, at: "2026-11-15", horizon: 1)
    guard leaseReport.years.first?.rent == 1_500, leaseReport.years.first?.plan.debt == 0,
      leaseReport.years.first?.afterTax(.paymentYear) == nil
    else { throw CheckFailure(description: "A property with a lease and no workbook or tax estimate must show its annual rent") }

    let loan = RealEstateEntry(kind: .loan, name: "Confirmed loan", day: "2026-01-01", values: ["amount": "10000"])
    var recorded = RealEstateProperty(name: "Native journal", entries: [
      loan,
      .init(kind: .balance, name: "Statement", day: "2026-01-01", values: ["amount": "10000"], relatedID: loan.id),
      .init(kind: .rent, name: "Rent", day: "2026-01-05", values: ["amount": "1000", "parking": "50", "utilities": "150"]),
      .init(kind: .expense, name: "Costs", day: "2026-01-05", values: ["amount": "230"]),
      .init(kind: .reserve, name: "Reserve", day: "2026-01-05", values: ["amount": "100"]),
      .init(kind: .payment, name: "Installment", day: "2026-01-05", values: ["amount": "120", "interest": "40"], relatedID: loan.id),
      .init(kind: .constructionInterest, name: "Commitment", day: "2026-01-06",
        values: ["amount": "15", "category": "commitment"], relatedID: loan.id),
      .init(kind: .constructionInterest, name: "Construction", day: "2026-01-06", values: ["amount": "20"]),
      .init(kind: .rent, name: "Future booking", day: "2026-01-21", values: ["amount": "900"]),
      .init(kind: .rent, name: "Planned payment", day: "2026-01-07", planned: true, values: ["amount": "400"])
    ])
    document.realEstate = [recorded]
    let booked = RealEstateAnnualCashFlow(property: recorded, document: document, at: "2026-01-15", recordedOnly: true)
    guard let year = booked.years.first, year.plan.end == "2026-01-15", year.beforePrincipalAndTax == 795, year.beforeTax == 675,
      year.plan.debt == 9_880, year.recoveries == 150, year.operatingCosts == 80, year.grossOperatingCosts == 230,
      year.loanTotal(loan.id, \.interest) == 40, year.loanTotal(loan.id, \.principal) == 120,
      year.loanTotal(loan.id, \.commitmentInterest) == 15, year.loanTotal(nil, \.constructionInterest) == 20,
      year.afterTax(.paymentYear) == nil
    else { throw CheckFailure(description: "Booked totals must use the cutoff, distinguish unassigned interest and omit estimated tax") }

    recorded.entries[2].transactionID = "missing"
    let unavailable = RealEstateAnnualCashFlow(property: recorded, document: document, at: "2026-01-15", recordedOnly: true)
    guard unavailable.years.first?.hasUnavailableBookings == true, unavailable.years.first?.beforeTax == nil,
      unavailable.years.first?.loanTotal(loan.id, \.principal) == nil
    else { throw CheckFailure(description: "A broken account link must leave the affected annual values open") }
  }

  private static func checkCapitalTimingAndSale() throws {
    var property = RealEstateProperty(name: "Calendar model", debtFree: true, entries: [
      .init(kind: .acquisition, name: "Home", day: "2026-01-01", planned: true, values: ["amount": "10000", "fees": "0"]),
      .init(kind: .capital, name: "Initial", day: "2026-01-01", planned: true, values: ["amount": "9000", "cashBuffer": "100"]),
      .init(kind: .capital, name: "Later", day: "2026-03-15", planned: true, values: ["amount": "300"]),
      .init(kind: .rentPlan, name: "Rent", day: "2026-01-01", planned: true, values: ["amount": "100"]),
      .init(kind: .tax, name: "Tax", day: "2026-01-01", planned: true, values: ["taxReviewed": "yes",
        "rate": "25", "depreciationMode": "linear", "depreciationRate": "0", "depreciationBasis": "10000",
        "depreciationStart": "2026-01-01", "taxMonth": "7"])
    ])
    let document = PortfolioDocument()
    let plan = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2, useActual: false)
    let timeline = plan.capitalHistory
    guard plan.initialCapital == 9_000, plan.purchaseFundingBuffer == -1_000, plan.cashBuffer == 100,
      timeline.first?.topUp == 1_000, timeline.first?.available == 100,
      plan.months[1].scheduledCapital == 0, plan.months[2].capitalByDay == ["2026-03-15": 300],
      timeline[2].contributed == 10_300, timeline[2].available == 600 else {
      throw CheckFailure(description: "Later contributions cannot fund acquisition, and the buffer can trigger a modeled top-up")
    }
    let taxYear = plan.years[0]
    let july = plan.months.first { $0.end == "2027-07-31" }
    guard taxYear.taxableIncome == 1_200, taxYear.estimatedTaxForYear == -300, taxYear.tax == 0,
      july?.taxPayment == -300, july?.cashAfterTax == -200,
      plan.capitalHistory(afterTax: true).last?.available == (timeline.last?.available ?? 0) - 300 else {
      throw CheckFailure(description: "Taxable income, tax accrual and July cash payment must reconcile")
    }
    let sale = RealEstateEntry(kind: .scenario, name: "Sell", day: "2027-12-15", planned: true,
      values: ["saleCostRate": "3", "financeRate": "5", "reinvestRate": "4"])
    let result = plan.estimateSale(sale)
    guard result.saleMonth == "2027-12-31", result.fees == 300, result.proceeds == 9_700,
      result.irr != nil, result.mirr != nil,
      let before = result.gain, plan.estimateSale(sale, afterTax: true).gain == before - 300 else {
      throw CheckFailure(description: "Percent sale costs and dated equity must reach both before- and after-tax scenarios")
    }
    let single = RealEstateProperty(name: "One calendar year", debtFree: true, entries: [
      .init(kind: .acquisition, name: "Purchase", day: "2025-12-31", planned: true,
        values: ["amount": "10000", "fees": "0", "valueGrowth": "10"]),
      .init(kind: .capital, name: "Equity", day: "2025-12-31", planned: true, values: ["amount": "10000"])
    ])
    let oneYear = RealEstateProjection(property: single, document: document, at: "2025-12-31", horizon: 2)
    let oneYearResult = oneYear.estimateSale(.init(kind: .scenario, name: "Sale", day: "2026-12-31",
      planned: true, values: ["fees": "0", "financeRate": "5", "reinvestRate": "4"]))
    guard oneYearResult.value == 11_000, abs((oneYearResult.irr ?? -.infinity) - 10) < 0.00001,
      abs((oneYearResult.mirr ?? -.infinity) - 10) < 0.00001 else {
      throw CheckFailure(description: "IRR and MIRR are annual percentage points using the actual contribution date")
    }
    property.entries.removeAll { $0.kind == .tax }
    let open = RealEstateProjection(property: property, document: document, at: "2026-12-31", horizon: 2)
    guard open.estimateSale(sale, afterTax: true).gain == nil, open.capitalHistory(afterTax: true).first?.available == nil else {
      throw CheckFailure(description: "Unavailable taxes cannot become zero in capital or sale forecasts")
    }
  }

  @MainActor private static func checkEditorValidation() throws {
    let document = PortfolioDocument()
    let property = try RealEstateExample.workbook()
    let rent = RealEstateEntry(kind: .rentPlan, name: "Rent", day: "2028-01-01", planned: true,
      values: ["amount": "800,00", "parking": "150,00", "vacancy": "2", "operatingAnnual": "400", "recoverableAnnual": "1000",
        "reservesAnnual": "500"])
    let normalized = try RealEstateStore.normalize(rent, in: property, document: document)
    let preview = RealEstateRentAssumptions(normalized)
    guard preview.monthlyRent == 950, preview.annualEffectiveRent == 11_172,
      preview.annualOwnerCosts == 420, preview.annualReserves == 500 else {
      throw CheckFailure(description: "The rent editor preview must reuse the same normalized assumptions as the projection")
    }
    var acquisition = RealEstateEntry(kind: .acquisition, name: "Purchase", day: "2026-09-01", planned: true,
      values: ["unitPrice": "400.000,00", "parkingPrice": "30.000,00", "notary": "5.000,00", "transferTax": "15.000,00",
        "completion": "2027-09-01"])
    let draft = try RealEstateStore.normalize(acquisition, in: property, document: document)
    guard draft.number("amount") == 430_000, draft.number("fees") == 20_000 else {
      throw CheckFailure(description: "Itemized acquisition values must replace archived aggregates")
    }
    acquisition.values["completion"] = "2026-02-28"
    let invalidRent = RealEstateEntry(kind: .rentPlan, name: "Rent", day: rent.day, planned: true,
      values: ["amount": "1", "vacancy": "101"])
    let invalidTax = RealEstateEntry(kind: .tax, name: "Tax", day: rent.day, planned: true,
      values: ["taxReviewed": "yes", "taxMonth": "13"])
    let invalidScenario = RealEstateEntry(kind: .scenario, name: "Sale", day: rent.day, planned: true,
      values: ["holdingYears": "10.5"])
    let invalidMilestone = RealEstateEntry(kind: .milestone, name: "Build", day: rent.day, planned: true,
      values: ["rate": "101"])
    let invalidExpense = RealEstateEntry(kind: .expense, name: "Expense", day: rent.day, values: ["amount": "100", "deductible": "101"])
    let invalidCapital = RealEstateEntry(kind: .capital, name: "Equity", day: rent.day, planned: true)
    for input in [acquisition, invalidRent, invalidTax, invalidScenario, invalidMilestone, invalidExpense, invalidCapital] {
      if case .success = Result(catching: { try RealEstateStore.normalize(input, in: property, document: document) }) {
        throw CheckFailure(description: "An invalid planning editor draft would be saved: " + input.kind.rawValue)
      }
    }
    let example = property.withIllustrativeTax(at: "2026-11-26")
    guard property.entries != example.entries, example.entries.filter({ $0.kind == .tax }).count == 1,
      example.entries.first(where: { $0.kind == .tax })?.number("taxMonth") == 7 else {
      throw CheckFailure(description: "Tax preview must be stored only in a separate, illustrative property copy")
    }
  }

  @MainActor private static func checkLocalWorkbook(at path: String, in folder: URL) throws {
    let property = try RealEstateWorkbook.load(URL(fileURLWithPath: path))
    var document = PortfolioDocument()
    document.realEstate = [property]
    let acquired = property.entries.first { $0.kind == .acquisition }
    if let schedule = property.sourceSheets?.first(where: { $0.id == "Abschreibungsplan" }) {
      guard let tax = property.entries.first(where: { $0.kind == .tax }),
        let method = tax.workbookDepreciation else { throw CheckFailure(description: "Read the active worksheet method") }
      for offset in 0..<30 {
        let n = offset + 5
        guard let amount = method.annual(tax, offset: offset)?.total,
          let cached = schedule.rows.first(where: { $0.id == n })?.cells["AA\(n)"].flatMap(parse),
          abs(amount - cached) <= 0.0051
        else { throw CheckFailure(description: "Reconcile each full model year to its independent worksheet value") }
      }
    }
    let plan = RealEstateProjection(property: property, document: document, at: "2026-11-26", horizon: 35)
    let years = Dictionary(uniqueKeysWithValues: plan.years.map { ($0.id,$0) })
    let archived = EstateWorkbookDebtChoice.conflicts(in: property).first { $0.year == "2028" }
    guard property.sourceSheets?.count == 13,
      let unit = acquired?.number("unitPrice"), let parking = acquired?.number("parkingPrice"),
      plan.purchasePrice == unit + parking, plan.months.count > 360,
      years["2028"]?.debt != nil, years["2028"]?.cashAfterTax == nil,
      archived?.lookupYear == "2027", property.entries.allSatisfy(\.planned)
    else { throw CheckFailure(description: "Expected LUMA9 inputs, native forecast, disputed source balances and a clean actual journal") }

    let financed = years["2028"]
    var inputsOnly = property
    inputsOnly.sourceSheets = nil
    inputsOnly.sourceName = nil
    inputsOnly.entries.removeAll { $0.kind == .annualPlan }
    var nativeDocument = document
    nativeDocument.realEstate = [inputsOnly]
    let annual = RealEstateAnnualCashFlow(property: inputsOnly, document: nativeDocument, at: "2026-11-26", horizon: 35)
    guard ["2026", "2027", "2028"].allSatisfy({ id in
      let row = annual.years.first { $0.id == id }
      return row?.beforeTax == years[id]?.cashFlow && row?.plan.debt == years[id]?.debt && row?.afterTax(.paymentYear) == nil
    }), annual.years.first(where: { $0.id == "2027" })?.grossRent != nil,
      let financingGap = annual.years.first(where: { $0.id == "2057" }), financingGap.plan.debt == nil
    else { throw CheckFailure(description: "LUMA9 annual cash flow must ignore archived workbook values without hiding gaps") }
    if let reference = ProcessInfo.processInfo.environment["COCKPIT_LUMA9_REFERENCE"] {
      let values = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: reference)))
      let actual: [String: Decimal?] = ["investment": plan.investment, "buffer": plan.purchaseFundingBuffer,
        "constructionInterest": years["2026"]?.constructionInterest, "partialRent": years["2027"]?.rent,
        "debt": financed?.debt, "cashFlow": financed?.cashFlow, "rent": financed?.rent]
      guard Set(actual.keys) == Set(values.keys), actual.allSatisfy({ key, amount in
        amount == values[key].flatMap(parse)
      }) else { throw CheckFailure(description: "LUMA9 forecast differs from the local independent reference") }
    }
    let real2028 = financed
    guard real2028?.tax == nil, real2028?.cashAfterTax == nil,
      plan.capitalHistory.contains(where: { ($0.topUp ?? 0) > 0 }),
      plan.issues.contains(where: { if case .refinancing = $0 { return true }; return false }) else {
      throw CheckFailure(description: "LUMA9 must report open tax and refinancing and derive dated capital needs")
    }
    let referenceSale = property.entries.first { $0.kind == .scenario }
    if var scenario = referenceSale {
      guard plan.estimateSale(scenario).proceeds == nil else {
        throw CheckFailure(description: "Archived workbook proceeds must not replace an open native scenario")
      }
      scenario.values["saleCostRate"] = "3"
      let alternative = RealEstateProjection(property: property, document: document, at: "2026-11-26",
        horizon: 35, refinancingRate: 4.5)
      guard alternative.estimateSale(scenario).proceeds != nil else {
        throw CheckFailure(description: "Configured LUMA9 sale scenario must close with a dated debt schedule")
      }
    } else { throw CheckFailure(description: "Expected both migrated sale scenarios") }
    let example = RealEstateProjection(property: property.withIllustrativeTax(at: "2026-11-26"),
      document: document, at: "2026-11-26", horizon: 4)
    guard let estimated2028 = example.years.first(where: { $0.id == "2028" }),
      let july2029 = example.months.first(where: { $0.end == "2029-07-31" }),
      estimated2028.estimatedTaxForYear != nil, july2029.taxPayment == estimated2028.estimatedTaxForYear else {
      throw CheckFailure(description: "LUMA9 tax preview must use monthly payment timing")
    }
    print("LUMA9 local · 13 sheets · investment \(plan.investment ?? 0) · before-tax cash 2028 \(financed?.cashFlow ?? 0) · debt 2028 \(financed?.debt ?? 0)")
    let database = ProcessInfo.processInfo.environment["COCKPIT_LUMA9_TEST_DATABASE"]
      .map { URL(fileURLWithPath: $0) } ?? folder.appendingPathComponent("luma.xlsx.sqlite")
    let store = try PortfolioStore.createNew(database)
    try store.save(document, name: "LUMA9 validation")
    let stored = try store.snapshot().document
    guard stored.realEstate == [property], RealEstateProjection(property: stored.realEstate![0],
      document: stored, at: "2026-11-26", horizon: 35).months == plan.months
    else { throw CheckFailure(description: "The original workbook and calculated forecast must survive SQLite persistence") }
    try checkLumaEdits(property, plan: plan, document: document, in: folder)
  }

  @MainActor private static func checkLumaEdits(_ original: RealEstateProperty, plan: RealEstateProjection,
    document: PortfolioDocument, in folder: URL
  ) throws {
    let day = "2026-11-26"
    var revised = original
    guard let acquisition = revised.entries.firstIndex(where: { $0.kind == .acquisition }),
      let rent = revised.entries.firstIndex(where: { $0.kind == .rentPlan }),
      let loan = revised.entries.firstIndex(where: { $0.kind == .loan && $0.values["workbookKey"] == "bank" }),
      let milestone = revised.entries.firstIndex(where: { $0.kind == .milestone }),
      let notary = revised.entries[acquisition].number("notary"),
      let monthly = revised.entries[rent].number("amount"),
      let interest = revised.entries[loan].number("rate"),
      let expectedInvestment = plan.investment else {
      throw CheckFailure(description: "Expected editable acquisition, operating and construction inputs from LUMA9")
    }
    revised.planningBaseline = .init(approvedOn: day, plan: plan)
    revised.entries[acquisition].values["notary"] = NSDecimalNumber(decimal: notary + 100).stringValue
    revised.entries[rent].values["amount"] = NSDecimalNumber(decimal: monthly + 10).stringValue
    revised.entries[loan].values["rate"] = NSDecimalNumber(decimal: interest + 0.25).stringValue
    revised.entries[milestone].values["note"] = "Isolated construction schedule check"
    for index in [acquisition, rent, loan, milestone] {
      revised.entries[index] = try RealEstateStore.normalize(revised.entries[index], in: revised, document: document)
    }
    revised.entries.append(try RealEstateStore.normalize(.init(kind: .capital, name: "Additional funding",
      day: "2028-04-15", planned: true, values: ["amount": "1.000,00"]), in: revised, document: document))
    revised.entries.append(try RealEstateStore.normalize(.init(kind: .expense, name: "Isolated cost",
      day: "2026-10-15", values: ["amount": "155", "deductible": "125"]), in: revised, document: document))
    let changed = RealEstateProjection(property: revised, document: document, at: day, horizon: 35)
    let originalYear = plan.years.first { $0.id == "2028" }
    let changedYear = changed.years.first { $0.id == "2028" }
    guard changed.investment == expectedInvestment + 100, changedYear?.rent != originalYear?.rent,
      changedYear?.debt != originalYear?.debt, changed.initialCapital == plan.initialCapital,
      changed.months.first(where: { $0.end == "2028-04-30" })?.capitalByDay["2028-04-15"] == 1_000,
      revised.sourceSheets == original.sourceSheets else {
      throw CheckFailure(description: "Native LUMA9 edits must recalculate dependent forecasts and leave source cells intact")
    }
    let actual = RealEstatePlanActual(property: revised, document: document, months: changed.months,
      from: "2026-10-01", through: "2026-10-31")
    let originalOct = plan.months.first { $0.end == "2026-10-31" }
    guard actual.actual?[.costs] == -155, actual.entries.count == 1,
      actual.plan[.costs] == originalOct.map({ -$0.operatingCosts }) else {
      throw CheckFailure(description: "A native LUMA9 booking must reconcile against the captured comparison month")
    }
    revised.planningClosedThrough = "2026-10-31"
    let closed = RealEstateProjection(property: revised, document: document, at: day, horizon: 35)
    guard closed.months.first(where: { $0.end == "2026-10-31" })?.operatingCash == -155 else {
      throw CheckFailure(description: "Closing the month must use confirmed LUMA9 expenses in the forecast")
    }
    var editedDocument = document
    editedDocument.realEstate = [revised]
    let database = folder.appendingPathComponent("luma-edits.sqlite")
    try PortfolioStore.createNew(database).save(editedDocument, name: "LUMA9 isolated changes")
    let readback = try PortfolioStore.openExisting(database).snapshot().document
    guard readback.realEstate == [revised] else {
      throw CheckFailure(description: "LUMA9 editor records, source archive, baseline and close date must survive reopening")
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
    guard let september = historical.months.first, september.isRecorded,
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
    let actual = RealEstatePlanActual.amounts(property: property, document: document, from: "2026-11-01", through: day)
    guard property.entries.first?.planned == true, actual?[.constructionInterest] == -230,
      actual?[.commitmentInterest] == -45, actual?[.principal] == 0 else {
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
      let forecast = target.entries.first(where: { $0.day == "2028-12-31" }),
      let outside = target.entries.first(where: { $0.day == "2030-12-31" }),
      let conflict = EstateWorkbookDebtChoice.conflicts(in: target).first
    else { throw CheckFailure(description: "Expected the template's annual forecasts and debt conflict") }
    guard conflict.year == "2028", conflict.lookupYear == "2027", forecast.number("beforeTaxForecast") == -2000,
      outside.number("balance") == nil, outside.number("amount") == nil, outside.number("value") == 400_000
    else { throw CheckFailure(description: "Expected the loan lookup year, comparable cash flow and gaps beyond coverage") }
    guard EstateWorkbookDebtChoice.conflicts(in: target).contains(where: {
      $0.year == "2029" && $0.lookupYear == "2028"
    }) else { throw CheckFailure(description: "Keep shifted balances visible beyond the financing sheet's calendar years") }

    target.entries[loan].planned = false
    let confirmed = target.entries[loan]
    let balance = RealEstateEntry(kind: .balance, name: "Statement", day: "2026-10-31",
      values: ["amount": "230000"], relatedID: confirmed.id)
    let manual = RealEstateEntry(kind: .annualPlan, name: "Alternative forecast", day: "2028-12-31",
      planned: true, values: ["amount": "650"])
    target.entries += [balance, manual]
    updated.entries[updatedLoan].values["amount"] = "280000"
    let result = EstateWorkbookUpdate(incoming: updated, target: target).property
    guard result.id == target.id, result.entries.contains(confirmed), result.entries.contains(balance),
      result.entries.contains(manual), result.entries.filter({ $0.kind == .loan }).count == 2,
      result.entries.first(where: { $0.id == forecast.id })?.number("amount") == 2400
    else { throw CheckFailure(description: "Expected the refresh to keep confirmed entries, manual plans and record IDs") }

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
    guard property.recordedPlanCashFlow(from: "2026-01-01", through: "2026-12-31",
      principal: .included, in: document) == 35,
      property.recordedPlanCashFlow(from: "2026-01-01", through: "2026-12-31",
        principal: .excluded, in: document) == 45,
      property.recordedPlanCashFlow(from: "2027-01-01", through: "2027-12-31",
        principal: .included, in: document) == nil
    else { throw CheckFailure(description: "Expected ownership-weighted operating cash without loan proceeds") }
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
    guard let year = incoming.entries.first(where: { $0.day == "2028-12-31" }),
      let choice = EstateWorkbookDebtChoice.archived(for: year, in: incoming),
      let last = incoming.entries.first(where: { $0.day == "2030-12-31" }),
      let outside = EstateWorkbookDebtChoice.archived(for: last, in: incoming)
    else { throw CheckFailure(description: "Expected archived forecasts for source selection") }
    let updated = choice.applying(.financing, to: year)
    let manual = outside.applying(.manual, to: last, manual: 250)
    guard updated.number("balance") == 363_000, choice.source(for: updated) == .financing,
      updated.number("amount") == year.number("amount"), updated.id == year.id,
      outside.applying(.cashFlow, to: last).number("balance") == nil,
      outside.source(for: manual) == .manual, manual.number("balance") == 250
    else { throw CheckFailure(description: "Expected source changes to preserve cash flow and skip cached fallback zeros") }

    var legacy = incoming
    for index in legacy.entries.indices {
      legacy.entries[index].values["workbookKey"] = nil
      if legacy.entries[index].id == year.id {
        legacy.entries[index].values["amount"] = "2300.00"
      }
    }
    let metadata = EstateWorkbookUpdate(incoming: incoming, target: legacy)
    let changed = EstateWorkbookUpdate(incoming: try RealEstateExample.workbook(updated: true), target: legacy)
    guard metadata.businessChangeCount == 0, metadata.metadataOnlyCount == legacy.entries.count,
      changed.businessChangeCount == 1,
      metadata.property.entries.first(where: { $0.id == year.id })?.values["workbookKey"] == "annual-2028"
    else { throw CheckFailure(description: "Expected workbook identifiers and decimal formatting to stay out of the business diff") }
  }

  private static func checkEffectiveStatus() throws {
    let unit = RealEstateEntry(kind: .unit, name: "Future unit", day: "2027-09-01")
    var lease = RealEstateEntry(kind: .lease, name: "Future lease", day: unit.day,
      values: ["until": "2027-10-31"], relatedID: unit.id)
    let property = RealEstateProperty(name: "Property", entries: [unit, lease])
    let startsLater = "2026-11-26"
    guard lease.effectiveStatus(at: startsLater) == .upcoming, property.unitUse(unit, at: startsLater) == "upcoming",
      lease.effectiveStatus(at: unit.day) == .active, property.unitUse(unit, at: unit.day) == "rented",
      lease.effectiveStatus(at: "2027-10-31") == .active, lease.effectiveStatus(at: "2027-11-01") == .ended
    else { throw CheckFailure(description: "Expected future contracts and units to become active on their effective date") }
    lease.planned = true
    guard lease.effectiveStatus(at: unit.day) == .planned else {
      throw CheckFailure(description: "Expected draft leases to remain planned")
    }
  }
}

