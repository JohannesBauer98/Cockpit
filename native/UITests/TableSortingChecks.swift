@testable import VermoegenApp
import Foundation
import PortfolioCore

@MainActor
func runTableSortingChecks() throws -> Int {
  struct Row: Identifiable {
    let id: String
    let name: String
    let amount: String?
    var summary = false
  }
  let rows = [
    Row(id: "ten", name: "Asset 10", amount: "10"),
    Row(id: "negative", name: "Asset 2", amount: "-2"),
    Row(id: "missing", name: "Asset 1", amount: nil),
    Row(id: "small", name: "Asset 3", amount: "0.000000000000000001"),
    Row(id: "tie", name: "Asset 4", amount: "10.0"),
    Row(id: "precise", name: "Asset 5", amount: "10.000000000000000001"),
    Row(id: "total", name: "Total", amount: "-100", summary: true),
  ]
  let name = TableColumnSort<Row>.text("name", { $0.name })
  let amount = TableColumnSort<Row>.decimal("amount", { $0.amount })
  func ids(_ order: [TableColumnSort<Row>], hidden: Bool = false) -> [String] {
    sortedTableRows(rows, using: order, hidingFinancialValues: hidden, pinned: { $0.summary }).map(\.id)
  }
  try require(ids([amount]) == ["missing", "negative", "small", "ten", "tie", "precise", "total"],
    "Amounts sort numerically with missing values, negatives, precise decimals and stable ties")
  try require(ids([amount.reversedOrder]) == ["precise", "ten", "tie", "small", "negative", "missing", "total"],
    "Descending amount sorting reverses values while preserving ties and the summary row")
  try require(ids([name]) == ["missing", "negative", "small", "tie", "precise", "ten", "total"],
    "Names use localized natural ordering")
  try require(ids([name.reversedOrder]) == ["ten", "precise", "tie", "small", "negative", "missing", "total"],
    "Text headers can sort in both directions")
  try require(ids([amount], hidden: true) == rows.map(\.id),
    "Masked financial columns cannot reveal their values through row order")
  try require(ids([amount, name], hidden: true) == ids([name]),
    "Visible secondary sorting continues to work when financial sorting is suppressed")
  try require(ids([amount, name]) == ["missing", "negative", "small", "tie", "ten", "precise", "total"],
    "Secondary columns break equal-value ties")
  let catalog = TableSortCatalog<Row>()
  _ = catalog.decimal("amount", { $0.id == "ten" ? "-5" : $0.amount })
  let refreshed = catalog.resolve([amount.reversedOrder])
  try require(refreshed.first?.order == .reverse
    && sortedTableRows(rows, using: refreshed).last?.id == "missing",
    "Refreshing report data retains the selected descending direction")
  try require(sortedTableRows(Array(rows.prefix(2)), using: refreshed).map(\.id) == ["negative", "ten"],
    "Selected columns use the new report values rather than stale captured values")
  try require(catalog.resolve([name]).isEmpty,
    "Columns removed from a dynamic report do not leave an invisible active sort")
  try require(sortedTableRows([Row](), using: [amount]).isEmpty,
    "Empty tables remain sortable")
  try require(sortedTableRows([rows[0]], using: [amount]).map(\.id) == ["ten"],
    "One-row tables remain sortable")
  let nonfinite = TableColumnSort<Row>.number("nonfinite", { _ in .nan })
  try require(sortedTableRows(rows, using: [nonfinite]).map(\.id) == rows.map(\.id),
    "Unavailable non-finite metrics preserve stable ordering")
  let selected = Set(["ten", "missing"])
  try require(Set(sortedTableRows(rows, using: [amount]).filter { selected.contains($0.id) }.map(\.id)) == selected,
    "Sorting preserves the row IDs used by selection and edit actions")
  var document = PortfolioDocument(version: 69, baseCurrency: "EUR")
  document.accounts = [Account(id: "a", name: "Old", currency: "EUR"), Account(id: "b", name: "Beta", currency: "EUR")]
  let bookings = [
    Transaction(id: "a", ownerType: "account", ownerId: "a", type: "DEPOSIT", date: "2024-01-02", amount: "10", currency: "EUR", shares: "0"),
    Transaction(id: "b", ownerType: "account", ownerId: "b", type: "DEPOSIT", date: "2024-01-01", amount: "2", currency: "EUR", shares: "0"),
  ]
  let owner = TableColumnSort<Transaction>.text("owner", { _ in "stale" })
  document.accounts[0].name = "Alpha"
  let current = currentBookingSortOrder([owner], document: document)
  try require(sortedTableRows(bookings, using: current).map(\.id) == ["a", "b"],
    "The journal and its CSV export use current account labels")
  return 15
}

struct TableSortingScenario: ViewCheckSuite {
  static let name = "design.sorting"
  static func run() throws { count += try runTableSortingChecks() }
}
