import Foundation
import PortfolioCore

@testable import DesignSystem
@testable import FeatureBookings
import AppContracts
import AppInterface
import ReferenceCases

@MainActor func runBookingEditorChecks() throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw CheckFailure(description: message) }
    count += 1
  }
  let draft = BookingTradeDraft(quote: "17,952")
  let localized = try draft.calculate(
    type: "BUY", shares: "10", fees: "1,00", taxes: "0,00", rate: nil)
  try expect(
    localized.total == "180.52", "Localized editor inputs match the approved design example")
  for (shares, quote, fee) in [
    ("0", "1", "0"), ("1", "-1", "0"), ("1", "1", "1.01"), ("1", "1", "0.001"),
    ("100000000000000000000", "1", "0"),
  ] {
    let invalid = try? TradeCalculation(type: "SELL", shares: shares, quote: quote, fees: fee)
    try expect(invalid == nil, "Invalid, over-precise and overflowing settlements cannot be saved")
  }
  let preservedCharges = [TransactionUnit(type: "FEE", amount: "1.0000", currency: "EUR")]
  let unchangedCharges = try editedTransactionCharges(
    preservedCharges, fee: "1.0000", tax: "", currency: "EUR")
  try expect(
    unchangedCharges == preservedCharges,
    "Unchanged imported charge text is preserved without rounding")
  let invalidCharge = try? editedTransactionCharges([], fee: "1,001", tax: "", currency: "EUR")
  try expect(invalidCharge == nil, "Charge inputs require cent precision before saving")
  let security = Security(
    id: "s", name: "Test", currency: "EUR",
    prices: [
      Price(date: "2025-01-01", value: "10"), Price(date: "2025-01-03", value: "12"),
    ],
    latest: Price(date: "2025-01-05", value: "15"))
  try expect(
    BookingTradeDraft.suggestedPrice(security, date: "2025-01-02")?.value == "10"
      && BookingTradeDraft.suggestedPrice(security, date: "2024-12-31") == nil,
    "Price suggestions never use future quotes")
  let document = PortfolioDocument(
    securities: [security],
    accounts: [
      Account(id: "a", name: "Same", currency: "EUR"),
      Account(id: "b", name: "Same", currency: "EUR"),
    ],
    portfolios: [
      Portfolio(id: "p", name: "Same", referenceAccountId: "a"),
      Portfolio(id: "retired", name: "Archived", referenceAccountId: "a", retired: true),
    ],
    portfolioGroups: [
      PortfolioGroup(id: "g", name: "Together", portfolioIds: ["p"], accountIds: ["a"])
    ])
  let booking = BookingSettlementDraft(
    ownerType: "portfolio", ownerId: "p", type: "BUY", date: WorkbenchFormat.day("2025-01-02")!,
    time: "10:00", amount: "", currency: "EUR", shares: "10", securityId: "s",
    note: "Shared settlement", peer: "a", target: "", targetAmount: "", fee: "1,00", tax: "",
    foreignGross: ForeignGrossDraft(), exDate: DividendExDateDraft(), trade: draft)
  let prepared = try booking.prepare(in: document, original: nil)
  var booked = document
  try LedgerCommands.upsert(prepared.transaction, in: &booked, peerAccountId: booking.peer)
  try expect(
    booked.transactions.count == 2
      && booked.transactions.allSatisfy { $0.amount == "180.52" && $0.crossEntryId != nil }
      && WorkbenchFormat.decimal(booked.transactions.first {
        $0.ownerType == "portfolio"
      }?.units.first?.amount) == Decimal(1),
    "A shared quote-based draft commits both linked legs with cent precision")
  let cashA = Account(id: "cash-a", name: "Cash A", currency: "EUR")
  let cashB = Account(id: "cash-b", name: "Cash B", currency: "EUR")
  let chf = Account(id: "cash-chf", name: "CHF Cash", currency: "CHF")
  let portfolioA = Portfolio(id: "portfolio-a", name: "Portfolio A", referenceAccountId: cashA.id)
  let portfolioB = Portfolio(id: "portfolio-b", name: "Portfolio B", referenceAccountId: cashB.id)
  let example = Security(id: "example", name: "Example Fund", currency: "EUR")
  let link = "trade-link"
  let buy = Transaction(id: "buy", ownerType: "portfolio", ownerId: portfolioA.id, type: "BUY",
    date: "2025-06-30T09:30", amount: "101.00", currency: "EUR", shares: "10",
    securityId: example.id, note: "Assignment", crossEntryId: link,
    units: [TransactionUnit(type: "FEE", amount: "1.00", currency: "EUR")])
  let cash = Transaction(id: "cash", ownerType: "account", ownerId: cashA.id, type: "BUY",
    date: buy.date, amount: buy.amount, currency: buy.currency, shares: "0",
    securityId: example.id, note: buy.note, crossEntryId: link)
  var reassigned = PortfolioDocument(securities: [example], accounts: [cashA, cashB, chf],
    portfolios: [portfolioA, portfolioB], transactions: [buy, cash])
  var movedPortfolio = buy
  movedPortfolio.ownerId = portfolioB.id
  try LedgerCommands.upsert(movedPortfolio, in: &reassigned, peerAccountId: cashA.id)
  try expect(
    reassigned.transactions.first { $0.id == buy.id }?.ownerId == portfolioB.id
      && reassigned.transactions.first { $0.id == cash.id }?.ownerId == cashA.id
      && reassigned.transactions.allSatisfy { $0.crossEntryId == link && $0.amount == "101.00" },
    "Editing an existing linked buy can move only the portfolio side and preserves the cash leg")
  var movedAccount = PortfolioDocument(securities: [example], accounts: [cashA, cashB, chf],
    portfolios: [portfolioA, portfolioB], transactions: [buy, cash])
  try LedgerCommands.upsert(buy, in: &movedAccount, peerAccountId: cashB.id)
  try expect(
    movedAccount.transactions.first { $0.id == buy.id }?.ownerId == portfolioA.id
      && movedAccount.transactions.first { $0.id == cash.id }?.ownerId == cashB.id,
    "Editing an existing linked buy can move only the settlement account")
  try LedgerCommands.upsert(movedPortfolio, in: &reassigned, peerAccountId: cashB.id)
  try expect(
    reassigned.transactions.first { $0.id == buy.id }?.ownerId == portfolioB.id
      && reassigned.transactions.first { $0.id == cash.id }?.ownerId == cashB.id
      && reassigned.transactions.first { $0.id == buy.id }?.units == buy.units,
    "Editing an existing linked buy can move both assignments without changing booked values")
  let sell = Transaction(id: "sell", ownerType: "portfolio", ownerId: portfolioA.id, type: "SELL",
    date: "2025-07-01T09:30", amount: "80.00", currency: "EUR", shares: "5",
    securityId: example.id, crossEntryId: "sell-link")
  let sellCash = Transaction(id: "sell-cash", ownerType: "account", ownerId: cashA.id,
    type: "SELL", date: sell.date, amount: sell.amount, currency: sell.currency, shares: "0",
    securityId: example.id, crossEntryId: sell.crossEntryId)
  var sellDocument = PortfolioDocument(securities: [example], accounts: [cashA, cashB],
    portfolios: [portfolioA, portfolioB], transactions: [sell, sellCash])
  var movedSell = sell
  movedSell.ownerId = portfolioB.id
  try LedgerCommands.upsert(movedSell, in: &sellDocument, peerAccountId: cashB.id)
  try expect(
    sellDocument.transactions.first { $0.id == sell.id }?.ownerId == portfolioB.id
      && sellDocument.transactions.first { $0.id == sellCash.id }?.ownerId == cashB.id
      && sellDocument.transactions.allSatisfy { $0.crossEntryId == "sell-link" },
    "Supported linked sells can move portfolio and account assignments as one edit")
  let invalidCurrency = BookingSettlementDraft(
    ownerType: "portfolio", ownerId: portfolioB.id, type: "BUY",
    date: WorkbenchFormat.day("2025-06-30")!, time: "09:30", amount: buy.amount,
    currency: buy.currency, shares: buy.shares, securityId: example.id, note: buy.note ?? "",
    peer: chf.id, target: "", targetAmount: "", fee: "1.00", tax: "",
    foreignGross: ForeignGrossDraft(), exDate: DividendExDateDraft(), trade: BookingTradeDraft())
  try expect(
    (try? invalidCurrency.prepare(in: reassigned, original: buy)) == nil,
    "A staged account in another currency is kept in the draft but blocked before saving")
  var deliveryDocument = PortfolioDocument(securities: [example], accounts: [cashA, cashB],
    portfolios: [portfolioA, portfolioB],
    transactions: [Transaction(id: "delivery", ownerType: "portfolio", ownerId: portfolioA.id,
      type: "DELIVERY_INBOUND", date: "2025-06-30T09:30", amount: "100.00",
      currency: "EUR", shares: "10", securityId: example.id)])
  var delivery = deliveryDocument.transactions[0]
  delivery.ownerId = portfolioB.id
  try LedgerCommands.upsert(delivery, in: &deliveryDocument)
  try expect(
    deliveryDocument.transactions.count == 1 && deliveryDocument.transactions[0].ownerId == portfolioB.id,
    "Cashless securities entries can move portfolios without creating a settlement row")
  var invalidReference = booking
  invalidReference.peer = ""
  try expect((try? invalidReference.prepare(in: document, original: nil)) == nil,
    "An unpaired portfolio trade cannot be submitted by either editor")
  let choices = BookingScopeChoice.choices(
    in: document, visibility: .active, retaining: .owner(.portfolio("retired")))
  try expect(
    choices.count == 6 && Set(choices.map(\.id)).count == 6,
    "Scope choices retain groups, selected inactive portfolios and distinct owner identities")
  let accounts = choices.filter { $0.category == .accounts }
  try expect(Set(accounts.map(\.name)).count == 2, "Identical account names remain disambiguated")
  try expect(
    choices.filter { $0.matches("same") && $0.category == .portfolios }.map(\.scope) == [
      .owner(.portfolio("p"))
    ] && choices.filter { $0.matches("same") && $0.category == .accounts }.count == 2,
    "Search retains matching entries in their respective account and portfolio sections")
  try expect(
    choices.contains { $0.scope == .group("g") && $0.matches("Together") },
    "Account groups remain searchable and selectable")
  let hidden = BookingScopeChoice.choices(in: document, visibility: .active, retaining: .all)
  try expect(
    !hidden.contains { $0.scope == .owner(.portfolio("retired")) },
    "Unselected inactive portfolios obey the existing visibility filter")
  return count
}

struct BookingEditorChecksScenario: ViewCheckSuite {
  static let name = "bookings.editor"
  static func run() throws { count += try runBookingEditorChecks() }
}
