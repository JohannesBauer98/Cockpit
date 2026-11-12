import AppContracts
import Foundation

package enum WorkbenchFormat {
  package static let locale = Locale(identifier: "de_DE")
  package static let posix = Locale(identifier: "en_US_POSIX")
  package static var calendar: Calendar {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = .current
    return value
  }

  package static func decimal(_ raw: String?) -> Decimal? {
    guard let raw, !raw.isEmpty else { return nil }
    return Decimal(string: raw, locale: posix)
  }

  package static func localizedDecimal(
    _ raw: String, label: String, fractionDigits: Int = 8
  ) throws -> String {
    var source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let fraction = "[0-9]{1,\(fractionDigits)}"
    if source.contains(",") {
      guard
        source.range(
          of: #"^([0-9]+|[0-9]{1,3}(\.[0-9]{3})+),\#(fraction)$"#,
          options: .regularExpression) != nil
      else {
        throw ViewInputError(L10n.text("%@: Enter a valid decimal number.", label))
      }
      source = source.replacingOccurrences(of: ".", with: "").replacingOccurrences(
        of: ",", with: ".")
    }
    guard source.range(of: #"^[0-9]{1,20}(\.\#(fraction))?$"#, options: .regularExpression) != nil,
      var result = decimal(source), result >= 0
    else {
      throw ViewInputError(L10n.text("%@: Enter a positive decimal number.", label))
    }
    return NSDecimalString(&result, posix)
  }

  package static func money(_ raw: String?, _ currency: String) -> String {
    guard let value = decimal(raw) else { return "—" }
    return value.formatted(.currency(code: currency).locale(locale))
  }

  package static func money(_ value: Double, _ currency: String) -> String {
    value.formatted(.currency(code: currency).locale(locale))
  }

  package static func quote(_ raw: String?, _ currency: String) -> String {
    guard let value = decimal(raw) else { return "—" }
    return value.formatted(.number.precision(.fractionLength(2...8)).locale(locale)) + " "
      + currency
  }

  package static func number(_ raw: String?) -> String {
    guard let value = decimal(raw) else { return "—" }
    return value.formatted(.number.precision(.fractionLength(0...8)).locale(locale))
  }

  package static func percent(
    _ value: Double?, signed: Bool = false, fractionDigits: ClosedRange<Int> = 2...2
  ) -> String {
    guard let value, value.isFinite else { return "—" }
    return (signed && value > 0 ? "+" : "")
      + value.formatted(.number.precision(.fractionLength(fractionDigits)).locale(locale)) + " %"
  }

  package static func day(_ value: String?) -> Date? {
    guard let value else { return nil }
    let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
  }

  package static func iso(_ value: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: value)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  package static func dayLabel(_ value: String?) -> String {
    guard let date = day(value) else { return "—" }
    return date.formatted(
      .dateTime.day(.twoDigits).month(.twoDigits).year().locale(AppLanguage.current.locale))
  }

  package static func transactionTime(_ value: String?) -> String {
    guard let value, value.dropFirst(10).first == "T" else { return "" }
    return String(value.dropFirst(11))
  }

  package static func transactionDate(
    _ day: Date, time: String, preserving original: String? = nil
  ) throws -> String {
    let date = iso(day)
    let input = trimmed(time)
    let originalTime = transactionTime(original)
    if input == originalTime {
      return date + (original.map { String($0.dropFirst(10)) } ?? "")
    }
    if input.isEmpty { return date }
    guard let normalized = normalizedClockTime(input) else {
      throw ViewInputError(
        L10n.text("Enter the time as hours and minutes, with optional seconds."))
    }
    if let original, normalized == normalizedClockTime(originalTime) {
      return date + String(original.dropFirst(10))
    }
    return date + "T" + normalized
  }

  private static func normalizedClockTime(_ input: String) -> String? {
    guard
      input.range(
        of: #"^(?:[01][0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9](?:[.,][0-9]{1,9})?)?$"#,
        options: .regularExpression
      ) != nil
    else { return nil }
    if input.count == 5 { return input + ":00" }
    return input.replacingOccurrences(of: ",", with: ".")
  }

  package static func trimmed(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  package static func validatedName(_ value: String, label: String = "Name") throws -> String {
    let result = trimmed(value)
    guard !result.isEmpty else { throw ViewInputError(L10n.text("%@ is required.", label)) }
    return result
  }

  package static func validatedCurrency(_ value: String) throws -> String {
    let result = trimmed(value).uppercased()
    guard result.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil else {
      throw ViewInputError(L10n.text("The currency must consist of three letters."))
    }
    return result
  }
}

package struct ViewInputError: LocalizedError {
  package let message: String
  package init(_ message: String) { self.message = message }
  package var errorDescription: String? { message }
}

package let bookingLabels: [String: String] = [
  "BUY": "Kauf", "SELL": "Verkauf", "DEPOSIT": "Einlage", "REMOVAL": "Entnahme",
  "DIVIDENDS": "Dividende", "INTEREST": "Zinsen", "INTEREST_CHARGE": "Zinsbelastung",
  "FEES": "Gebühren", "FEES_REFUND": "Gebührenerstattung", "TAXES": "Steuern",
  "TAX_REFUND": "Steuererstattung", "DELIVERY_INBOUND": "Einlieferung",
  "DELIVERY_OUTBOUND": "Auslieferung", "TRANSFER_IN": "Umbuchung Eingang",
  "TRANSFER_OUT": "Umbuchung Ausgang",
]

package func bookingLabel(_ type: String) -> String {
  bookingLabels[type].map { L10n.legacyText($0) } ?? type
}
