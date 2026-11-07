import Foundation
import PortfolioCore

@testable import VermoegenApp

struct CheckGroupMemberListScenario: ViewCheckSuite {
  static let name = "accounts.groupmemberlist"

  static func run() throws {
    let document = PortfolioDocument(
      baseCurrency: "EUR", securities: [],
      accounts: [
        Account(id: "cash", name: "Everyday", currency: "EUR"),
        Account(id: "shared", name: "München", currency: "USD"),
      ],
      portfolios: [
        Portfolio(id: "shared", name: "München"),
        Portfolio(id: "retired", name: "Old portfolio", retired: true),
        Portfolio(id: "hidden", name: "Other inactive", retired: true),
      ], transactions: [])
    let selected: Set<LedgerDetailTarget> = [.account("shared"), .portfolio("retired")]
    func rows(_ search: String = "", _ filter: GroupMemberFilter = .all) -> [GroupMemberChoice] {
      groupMemberChoices(
        in: document, visibility: .active, retainingPortfolios: ["retired"],
        selected: selected, search: search, filter: filter)
    }
    try require(
      rows().map(\.id) == [
        .account("shared"), .portfolio("retired"), .account("cash"), .portfolio("shared"),
      ],
      "Selected members come first; selected inactive portfolios remain editable and other inactive portfolios stay hidden"
    )
    try require(
      Set(rows().map(\.id)).count == 4,
      "Accounts and portfolios with the same persisted ID remain independent rows")
    try require(
      rows("  MUNCHEN \n").map(\.id) == [.account("shared"), .portfolio("shared")]
        && rows("usd").map(\.id) == [.account("shared")],
      "Search ignores case, diacritics and surrounding whitespace and matches account currencies")
    try require(
      rows("", .accounts).map(\.id) == [.account("shared"), .account("cash")]
        && rows("", .portfolios).map(\.id) == [.portfolio("retired"), .portfolio("shared")]
        && rows("missing").isEmpty,
      "Type and search filters restrict visible choices without changing the draft")

    var group = PortfolioGroup(
      id: "group", name: "Group", portfolioIds: ["shared", "retired"], accountIds: ["shared"],
      accountWeights: ["shared": 1250], portfolioWeights: ["shared": 7550])
    let weights = GroupWeightDraft(group)
    _ = rows("nothing", .portfolios)
    try weights.apply(to: &group, in: document)
    try require(
      group.accountIds == ["shared"] && group.portfolioIds == ["shared", "retired"]
        && group.accountWeight("shared") == 1250 && group.portfolioWeight("shared") == 7550
        && group.portfolioWeight("retired") == 10000,
      "Filtering leaves hidden selections, distinct typed weights and default weights intact")
  }
}
