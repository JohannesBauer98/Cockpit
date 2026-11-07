import AppContracts
import AppInterface
import DesignSystem
import FeatureAccounts
import FeatureAllocation
import FeatureAnalysis
import FeatureBookings
import FeatureCurrencies
import FeatureDashboards
import FeatureImports
import FeaturePayments
import FeaturePlanning
import FeatureSecurities
import FeatureSettings
import Foundation
import PortfolioCore

enum WorkbenchSearchDestination: Hashable, Sendable {
  case section(String)
  case security(String)
  case account(String)
  case portfolio(String)
  case transaction(String)
}

struct WorkbenchSearchSection: Sendable {
  let id: String
  let title: String
  let icon: String
  var keywords: [String] = []
}

struct WorkbenchSearchResult: Identifiable, Sendable {
  let id: WorkbenchSearchDestination
  let title: String
  let subtitle: String
  let icon: String
}

struct WorkbenchSearchIndex: Sendable {
  private struct Entry: Sendable {
    let result: WorkbenchSearchResult
    let title: String
    let aliases: [String]
    let searchable: String
    let assetRetired: Bool?

    init(
      _ result: WorkbenchSearchResult, keys: [String] = [], context: [String] = [],
      assetRetired: Bool? = nil
    ) {
      self.result = result
      title = WorkbenchSearchIndex.normalized(result.title)
      aliases = keys.map(WorkbenchSearchIndex.normalized)
      searchable = ([title] + aliases + [result.subtitle] + context)
        .map(WorkbenchSearchIndex.normalized).joined(separator: " ")
      self.assetRetired = assetRetired
    }
  }

  private let entries: [Entry]
  private let sections: [WorkbenchSearchResult]

  init(
    document: PortfolioDocument, sections: [WorkbenchSearchSection],
    hidesFinancialValues: Bool = false
  ) {
    let sectionEntries = sections.map { section in
      Entry(
        WorkbenchSearchResult(
          id: .section(section.id), title: section.title, subtitle: L10n.text("View"),
          icon: section.icon),
        keys: section.keywords)
    }
    self.sections = sectionEntries.map(\.result)
    let owners = LedgerOwnerNames(document)
    let securities = Dictionary(
      document.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    func notes(_ note: String?) -> [String] {
      if !hidesFinancialValues, let note { [note] } else { [] }
    }
    let securityEntries = document.securities.map { security in
      let identifiers = [security.isin, security.wkn, security.ticker].compactMap { $0 }
      let kind = security.retired == true ? L10n.text("Security (Inactive)") : L10n.text("Security")
      return Entry(
        WorkbenchSearchResult(
          id: .security(security.id), title: security.name,
          subtitle: ([kind] + identifiers).joined(separator: " · "),
          icon: "chart.line.uptrend.xyaxis"),
        keys: identifiers, context: [security.currency] + notes(security.note),
        assetRetired: security.retired ?? false)
    }
    let accountEntries = document.accounts.map { account in
      Entry(
        WorkbenchSearchResult(
          id: .account(account.id), title: account.name,
          subtitle: L10n.text("Account · %@", account.currency),
          icon: "building.columns"),
        context: notes(account.note))
    }
    let portfolioEntries = document.portfolios.map { portfolio in
      Entry(
        WorkbenchSearchResult(
          id: .portfolio(portfolio.id), title: portfolio.name,
          subtitle: portfolio.retired == true
            ? L10n.text("Portfolio (Inactive)") : L10n.text("Portfolio"),
          icon: "tray.full"),
        context: notes(portfolio.note) + [
          portfolio.referenceAccountId.flatMap { owners[.account($0)] } ?? ""
        ], assetRetired: portfolio.retired ?? false)
    }
    let transactionEntries = document.transactions.sorted { $0.date > $1.date }.map { transaction in
      let security = transaction.securityId.flatMap { securities[$0] }
      let owner = owners[transaction] ?? L10n.text("Account or Portfolio")
      let type = bookingLabel(transaction.type)
      let day = WorkbenchFormat.dayLabel(transaction.date)
      let values =
        hidesFinancialValues
        ? [] : [WorkbenchFormat.money(transaction.amount, transaction.currency)]
      let subtitle = ([L10n.text("Transaction"), day, owner] + values + notes(transaction.note))
        .joined(separator: " · ")
      let title = security.map { "\(type) · \($0.name)" } ?? type
      let related = [security?.isin, security?.wkn, security?.ticker].compactMap { $0 }
      return Entry(
        WorkbenchSearchResult(
          id: .transaction(transaction.id), title: title, subtitle: subtitle,
          icon: "list.bullet.rectangle"),
        keys: [transaction.id],
        context: [transaction.date, transaction.type, transaction.currency] + related
          + (hidesFinancialValues ? [] : [transaction.amount]))
    }
    entries =
      sectionEntries + securityEntries + accountEntries + portfolioEntries + transactionEntries
  }

  func results(
    matching query: String, limit: Int = 36, visibility: AssetVisibility = .active
  ) -> [WorkbenchSearchResult] {
    guard limit > 0 else { return [] }
    let tokens = Self.normalized(query).split(whereSeparator: \.isWhitespace)
    guard !tokens.isEmpty else { return Array(sections.prefix(limit)) }
    let phrase = tokens.joined(separator: " ")
    var matches = Array(repeating: [WorkbenchSearchResult](), count: 5)
    for entry in entries where tokens.allSatisfy({ entry.searchable.contains($0) }) {
      if let retired = entry.assetRetired, !visibility.includes(retired: retired) { continue }
      let score: Int
      if entry.title == phrase {
        score = 0
      } else if entry.aliases.contains(phrase) {
        score = 1
      } else if entry.title.hasPrefix(phrase) {
        score = 2
      } else if entry.title.contains(phrase) {
        score = 3
      } else {
        score = 4
      }
      if matches[score].count < limit { matches[score].append(entry.result) }
    }
    return Array(matches.joined().prefix(limit))
  }

  private static func normalized(_ value: String) -> String {
    value.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
      locale: WorkbenchFormat.locale)
  }
}
