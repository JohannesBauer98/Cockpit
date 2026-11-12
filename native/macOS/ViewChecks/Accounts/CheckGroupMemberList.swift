import Foundation
import PortfolioCore

@testable import CockpitApp

struct CheckGroupMemberListScenario: ViewCheckSuite {
  static let name = "accounts.groupmemberlist"

  static func run() throws {
    let document = PortfolioDocument(
      baseCurrency: "EUR", securities: [],
      accounts: [
        Account(id: "cash", name: "Everyday", currency: "EUR"),
        Account(id: "archived-cash", name: "Old cash", currency: "EUR", retired: true),
        Account(id: "active-cash", name: "Active cash", currency: "EUR", retired: false),
        Account(id: "shared", name: "München", currency: "USD"),
      ],
      portfolios: [
        Portfolio(id: "shared", name: "München"),
        Portfolio(id: "retired", name: "Old portfolio", retired: true),
        Portfolio(id: "hidden", name: "Other inactive", retired: true),
      ], transactions: [])
    let selected: Set<LedgerDetailTarget> = [.account("shared"), .account("archived-cash"), .portfolio("retired")]
    func rows(_ search: String = "", _ filter: GroupMemberFilter = .all, showInactive: Bool = false) -> [GroupMemberChoice] {
      groupMemberChoices(
        in: document, showInactive: showInactive,
        selected: selected, search: search, filter: filter)
    }
    try require(
      rows().map(\.id) == [
        .account("shared"), .account("cash"), .account("active-cash"), .portfolio("shared"),
      ],
      "Selected members come first within each type; inactive accounts and portfolios are hidden by default"
    )
    try require(
      Set(rows().map(\.id)).count == 4,
      "Accounts and portfolios with the same persisted ID remain independent rows")
    try require(
      rows("  MUNCHEN \n").map(\.id) == [.account("shared"), .portfolio("shared")]
        && rows("usd").map(\.id) == [.account("shared")],
      "Search ignores case, diacritics and surrounding whitespace and matches account currencies")
    try require(
      rows("", .accounts).map(\.id) == [.account("shared"), .account("cash"), .account("active-cash")]
        && rows("", .portfolios).map(\.id) == [.portfolio("shared")]
        && rows("missing").isEmpty,
      "Type and search filters restrict visible choices without changing the draft")

    try require(
      rows(showInactive: true).map(\.id) == [
        .account("archived-cash"), .account("shared"), .account("cash"), .account("active-cash"),
        .portfolio("retired"), .portfolio("shared"), .portfolio("hidden"),
      ] && rows("old", .accounts, showInactive: true).map(\.id) == [.account("archived-cash")]
        && rows("old", .accounts).isEmpty,
      "Show inactive reveals both selected and unselected inactive owners; search and type still apply")

    var group = PortfolioGroup(
      id: "group", name: "Group", portfolioIds: ["shared", "retired"], accountIds: ["shared", "archived-cash"],
      accountWeights: ["shared": 1250, "archived-cash": 2200], portfolioWeights: ["shared": 7550])
    let weights = GroupWeightDraft(group)
    _ = rows("nothing", .portfolios)
    _ = rows(showInactive: true)
    _ = rows()
    try weights.apply(to: &group, in: document)
    try require(
      group.accountIds == ["shared", "archived-cash"]
        && group.accountWeight("archived-cash") == 2200 && group.portfolioIds == ["shared", "retired"]
        && group.accountWeight("shared") == 1250 && group.portfolioWeight("shared") == 7550
        && group.portfolioWeight("retired") == 10000,
      "Filtering leaves hidden selections, distinct typed weights and default weights intact")
  }
}
