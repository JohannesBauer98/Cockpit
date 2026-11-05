import Foundation
import PortfolioCore

struct GroupWeightDraft {
  private var entries: [String: String]

  init(_ group: PortfolioGroup? = nil) {
    entries = (group?.weights ?? [:]).mapValues(Self.editableText)
  }

  subscript(id: String) -> String {
    get { entries[id, default: "100"] }
    set { entries[id] = newValue }
  }

  func weights(for memberIds: [String], names: [String: String]) throws -> [String: Int]? {
    var weights: [String: Int] = [:]
    for id in memberIds {
      let name = names[id] ?? id
      let input = try WorkbenchFormat.localizedDecimal(
        self[id], label: "Anteil für \(name)", fractionDigits: 2)
      guard let percent = WorkbenchFormat.decimal(input),
        percent > 0, percent <= 100
      else {
        throw ViewInputError("Der Anteil für \(name) muss zwischen 0,01 und 100 Prozent liegen.")
      }
      if percent != 100 {
        weights[id] = NSDecimalNumber(decimal: percent * 100).intValue
      }
    }
    return weights.isEmpty ? nil : weights
  }

  static func display(_ weight: Int?) -> String {
    editableText(weight ?? 10_000) + "\u{00a0}%"
  }

  private static func editableText(_ weight: Int) -> String {
    (Decimal(weight) / 100).formatted(
      .number.precision(.fractionLength(0...2)).locale(WorkbenchFormat.locale))
  }
}
