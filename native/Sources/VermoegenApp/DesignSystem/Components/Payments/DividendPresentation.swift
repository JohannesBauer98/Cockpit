import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package struct DividendEventRow: Identifiable, Equatable {
  package let id: Int
  package let exDate: String?
  package let paymentDate: String?
  package let amount: String?
  package let currency: String?
  package let source: String?
  package let details: String?

  package var amountLabel: String {
    guard WorkbenchFormat.decimal(amount) != nil else {
      return L10n.text("Unknown", key: "report.unknown")
    }
    guard let currency else {
      return WorkbenchFormat.number(amount) + L10n.text(" · Unknown currency")
    }
    return WorkbenchFormat.quote(amount, currency)
  }

  package var sourceLabel: String {
    guard let source else { return L10n.text("Unknown", key: "report.unknown") }
    return source.lowercased() == "divvydiary.com" ? "DivvyDiary" : source
  }

  package static func rows(_ events: [SecurityEvent]) -> [Self] {
    events.enumerated().compactMap { index, event -> Self? in
      guard event.type == "DIVIDEND_PAYMENT" else { return nil }
      return Self(
        id: index, exDate: dividendDay(event.date),
        paymentDate: dividendDay(event.paymentDate),
        amount: nonempty(event.amount),
        currency: nonempty(event.currency),
        source: nonempty(event.source),
        details: nonempty(event.details))
    }.sorted { lhs, rhs in
      let left = lhs.exDate ?? lhs.paymentDate ?? ""
      let right = rhs.exDate ?? rhs.paymentDate ?? ""
      return left == right ? lhs.id < rhs.id : left > right
    }
  }

  package init(
    id: Int, exDate: String? = nil, paymentDate: String? = nil, amount: String? = nil,
    currency: String? = nil, source: String? = nil, details: String? = nil
  ) {
    self.id = id
    self.exDate = exDate
    self.paymentDate = paymentDate
    self.amount = amount
    self.currency = currency
    self.source = source
    self.details = details
  }
}

package struct DividendExDateDraft: Equatable {
  private let original: String?
  private(set) package var value: String?

  package init(_ original: String? = nil) {
    self.original = original
    value = original
  }

  package var day: String? { dividendDay(value.map { String($0.prefix(10)) }) }

  package mutating func choose(_ day: String) {
    guard dividendDay(day) != nil, day != self.day else { return }
    value = original.map { String($0.prefix(10)) } == day ? original : day + "T00:00:00"
  }

  package mutating func clear() { value = nil }
}

package struct DividendExDateProposal: Equatable {
  package let securityId: String
  package let bookingDay: String
  package let exDate: String

  package static func find(for security: Security, bookingDay: String) throws -> Self? {
    try findDividendExDate(paymentDate: bookingDay, events: security.events ?? []).map {
      Self(securityId: security.id, bookingDay: bookingDay, exDate: $0)
    }
  }

  package func isCurrent(for securityId: String?, bookingDay: String) -> Bool {
    self.securityId == securityId && self.bookingDay == bookingDay
  }

  package init(securityId: String, bookingDay: String, exDate: String) {
    self.securityId = securityId
    self.bookingDay = bookingDay
    self.exDate = exDate
  }
}

package func dividendDay(_ value: String?) -> String? {
  guard let value, value.count == 10, let day = WorkbenchFormat.day(value),
    WorkbenchFormat.iso(day) == value
  else { return nil }
  return value
}

package func nonempty(_ value: String?) -> String? {
  value.map(WorkbenchFormat.trimmed).flatMap { $0.isEmpty ? nil : $0 }
}
