import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum EstateWorkbookActual {
  package static func entry(property: RealEstateProperty, sheet: String, cell: String, day: String,
    through today: String, kind: RealEstateKind, amount: String, name: String, lease: UUID? = nil
  ) throws -> RealEstateEntry {
    let address = cell.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard let cached = value(property: property, sheet: sheet, cell: address), cached != 0,
      WorkbenchFormat.day(day).map({ WorkbenchFormat.iso($0) == day }) == true, day <= today,
      [.rent, .expense, .refund, .constructionInterest].contains(kind)
    else { throw EstateInputError(L10n.text("Choose a numeric workbook cell, a booking type and an actual date.")) }
    let normalized = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Amount"))
    guard let booked = WorkbenchFormat.decimal(normalized), booked > 0 else {
      throw EstateInputError(L10n.text("Enter an amount greater than zero."))
    }
    let receipt = kind == .rent || kind == .refund
    guard (receipt ? cached > 0 : cached < 0) || sheet != "Jahres-Cashflow-Ist" else {
      throw EstateInputError(L10n.text("Choose a booking type that matches the sign of the cash-flow cell."))
    }
    if let lease {
      guard kind == .rent, property.entries.contains(where: { $0.id == lease && $0.kind == .lease &&
        $0.effectiveStatus(at: day) == .active }) else {
        throw EstateInputError(L10n.text("Choose a lease effective on the booking date."))
      }
    }
    let key = sheet + "!" + address
    guard !property.entries.contains(where: {
      $0.values["workbookActualCell"] == key ||
        (!$0.planned && $0.kind == kind && $0.day == day && $0.number("amount") == booked &&
          (lease == nil || $0.relatedID == nil || $0.relatedID == lease))
    }) else { throw EstateInputError(L10n.text("This cell or an identical property booking already exists.")) }
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return .init(kind: kind, name: title.isEmpty ? kind.title : title, day: day, values: [
      "amount": normalized, "source": key, "workbookActualCell": key
    ], relatedID: kind == .rent ? lease : nil)
  }

  static func value(property: RealEstateProperty, sheet: String, cell: String) -> Decimal? {
    guard sheet.hasSuffix("-Ist"),
      let row = cell.firstIndex(where: \.isNumber),
      cell[..<row].range(of: #"^[A-Z]{1,3}$"#, options: .regularExpression) != nil,
      let rowNumber = Int(cell[row...]), rowNumber > 0,
      let source = property.sourceSheets?.first(where: { $0.id == sheet }) else { return nil }
    return WorkbenchFormat.decimal(source.rows.first(where: { $0.id == rowNumber })?.cells[cell])
  }

}
