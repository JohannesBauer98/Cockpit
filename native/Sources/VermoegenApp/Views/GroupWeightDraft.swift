import Foundation
import PortfolioCore

struct GroupWeightDraft {
  private var entries: [LedgerDetailTarget: String] = [:]

  init(_ group: PortfolioGroup? = nil) {
    guard let group else { return }
    for id in group.accountIds { entries[.account(id)] = Self.editableText(group.accountWeight(id)) }
    for id in group.portfolioIds {
      entries[.portfolio(id)] = Self.editableText(group.portfolioWeight(id))
    }
  }

  subscript(target: LedgerDetailTarget) -> String {
    get { entries[target, default: "100"] }
    set { entries[target] = newValue }
  }

  func apply(to group: inout PortfolioGroup, in document: PortfolioDocument) throws {
    let names = LedgerOwnerNames(document)
    func read(_ target: LedgerDetailTarget, type: String) throws -> Int? {
      let name = names[target].map { "\(type) \($0)" } ?? type
      let input = try WorkbenchFormat.localizedDecimal(
        self[target], label: L10n.text("Anteil für %@", name), fractionDigits: 2)
      guard let percent = WorkbenchFormat.decimal(input),
        percent > 0, percent <= 100
      else {
        throw ViewInputError(
          L10n.text("Der Anteil für %@ muss zwischen 0,01 und 100 Prozent liegen.", name))
      }
      return percent == 100 ? nil : NSDecimalNumber(decimal: percent * 100).intValue
    }
    var accounts: [String: Int] = [:], portfolios: [String: Int] = [:]
    for id in group.accountIds { accounts[id] = try read(.account(id), type: L10n.text("Konto")) }
    for id in group.portfolioIds {
      portfolios[id] = try read(.portfolio(id), type: L10n.text("Depot"))
    }
    group.weights = nil
    group.accountWeights = accounts.isEmpty ? nil : accounts
    group.portfolioWeights = portfolios.isEmpty ? nil : portfolios
  }

  static func display(_ weight: Int?) -> String {
    editableText(weight ?? 10_000) + "\u{00a0}%"
  }

  private static func editableText(_ weight: Int) -> String {
    (Decimal(weight) / 100).formatted(
      .number.precision(.fractionLength(0...2)).locale(WorkbenchFormat.locale))
  }
}
