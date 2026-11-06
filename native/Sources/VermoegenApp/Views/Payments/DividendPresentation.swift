import Foundation
import PortfolioCore

struct DividendEventRow: Identifiable, Equatable {
  let id: Int
  let exDate: String?
  let paymentDate: String?
  let amount: String?
  let currency: String?
  let source: String?
  let details: String?

  var amountLabel: String {
    guard WorkbenchFormat.decimal(amount) != nil else { return L10n.text("Unknown", key: "report.unknown") }
    guard let currency else {
      return WorkbenchFormat.number(amount) + L10n.text(" · Unknown currency")
    }
    return WorkbenchFormat.quote(amount, currency)
  }

  var sourceLabel: String {
    guard let source else { return L10n.text("Unknown", key: "report.unknown") }
    return source.lowercased() == "divvydiary.com" ? "DivvyDiary" : source
  }

  static func rows(_ events: [SecurityEvent]) -> [Self] {
    events.enumerated().compactMap { index, event -> Self? in
      guard event.type == "DIVIDEND_PAYMENT" else { return nil }
      return Self(
        id: index, exDate: dividendDay(event.date), paymentDate: dividendDay(event.paymentDate),
        amount: nonempty(event.amount), currency: nonempty(event.currency),
        source: nonempty(event.source), details: nonempty(event.details))
    }.sorted { lhs, rhs in
      let left = lhs.exDate ?? lhs.paymentDate ?? ""
      let right = rhs.exDate ?? rhs.paymentDate ?? ""
      return left == right ? lhs.id < rhs.id : left > right
    }
  }
}

struct DividendExDateDraft: Equatable {
  private let original: String?
  private(set) var value: String?

  init(_ original: String? = nil) {
    self.original = original
    value = original
  }

  var day: String? { dividendDay(value.map { String($0.prefix(10)) }) }

  mutating func choose(_ day: String) {
    guard dividendDay(day) != nil, day != self.day else { return }
    value = original.map { String($0.prefix(10)) } == day ? original : day + "T00:00:00"
  }

  mutating func clear() { value = nil }
}

struct DividendExDateProposal: Equatable {
  let securityId: String
  let bookingDay: String
  let exDate: String

  static func find(for security: Security, bookingDay: String) throws -> Self? {
    try findDividendExDate(paymentDate: bookingDay, events: security.events ?? []).map {
      Self(securityId: security.id, bookingDay: bookingDay, exDate: $0)
    }
  }

  func isCurrent(for securityId: String?, bookingDay: String) -> Bool {
    self.securityId == securityId && self.bookingDay == bookingDay
  }
}

private func dividendDay(_ value: String?) -> String? {
  guard let value, value.count == 10, let day = WorkbenchFormat.day(value),
    WorkbenchFormat.iso(day) == value
  else { return nil }
  return value
}

private func nonempty(_ value: String?) -> String? {
  value.map(WorkbenchFormat.trimmed).flatMap { $0.isEmpty ? nil : $0 }
}
