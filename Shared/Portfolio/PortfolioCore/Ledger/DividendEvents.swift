import Foundation

public struct DividendEventMerge: Sendable, Equatable {
  public var security: Security
  public var added: Int
  public var removed: Int
  public var changed: Bool
}

/// PP chooses the payment date closest to the booking date within five days;
/// equal distances prefer the earlier payment date and then input order.
/// Empty booking/ex-dates represent PP's absent LocalDate.
public func findDividendExDate(paymentDate: String?, events: [SecurityEvent]) throws -> String? {
  guard let paymentDate, !paymentDate.isEmpty else { return nil }
  guard let booked = parseDay(paymentDate) else {
    throw PortfolioCalculationError.invalidDate(paymentDate)
  }
  var candidates: [(difference: Double, payment: String, order: Int, exDate: String)] = []
  for (index, event) in events.enumerated() where event.type == "DIVIDEND_PAYMENT" {
    guard !event.date.isEmpty, let payment = event.paymentDate, !payment.isEmpty else { continue }
    guard parseDay(event.date) != nil else {
      throw PortfolioCalculationError.invalidDate(event.date)
    }
    guard let paid = parseDay(payment) else { throw PortfolioCalculationError.invalidDate(payment) }
    let distance = abs(paid.timeIntervalSince(booked) / 86400)
    if distance <= 5 { candidates.append((distance, payment, index, event.date)) }
  }
  return candidates.min {
    ($0.difference, $0.payment, $0.order) < ($1.difference, $1.payment, $1.order)
  }?.exDate
}

private struct DividendIdentity: Hashable {
  let date: String
  let type: String
  let details: String?
  let source: String?
  let paymentDate: String?
  let amountCents: String?
  let currency: String?
}
private func dividendIdentity(_ event: SecurityEvent) throws -> DividendIdentity {
  guard event.type == "DIVIDEND_PAYMENT" else {
    throw PortfolioCalculationError.unsupported(
      "Nur Dividendenereignisse können abgeglichen werden.")
  }
  if !event.date.isEmpty && !validDay(event.date) {
    throw PortfolioCalculationError.invalidDate(event.date)
  }
  let payment = event.paymentDate.flatMap { $0.isEmpty ? nil : $0 }
  if let payment, !validDay(payment) { throw PortfolioCalculationError.invalidDate(payment) }
  let amountCents: String?
  if let amount = event.amount {
    guard let currency = event.currency, !currency.isEmpty else {
      throw PortfolioCalculationError.unsupported("Dividendenbetrag hat keine Währung.")
    }
    let value = try decimal(amount)
    guard value == rounded(value), abs(value * 100) <= Decimal(Int64.max) else {
      throw PortfolioCalculationError.unsupported(
        "Dividendenbetrag ist nicht im Centbereich darstellbar.")
    }
    amountCents = decimalString(value * 100)
  } else {
    guard event.currency == nil else {
      throw PortfolioCalculationError.unsupported("Dividendenwährung ohne Betrag.")
    }
    amountCents = nil
  }
  return DividendIdentity(
    date: event.date, type: event.type, details: event.details,
    source: event.source, paymentDate: payment, amountCents: amountCents, currency: event.currency)
}

/// Mirrors PP's non-empty provider update, retaining matched XML source paths
/// and all non-dividend events. A duplicate semantic identity is rejected:
/// PP's remove-if behavior can otherwise delete even an equal matched event.
/// Empty provider results are always a no-op, including for legacy metadata.
public func mergeDividendEvents(_ security: Security, incoming: [SecurityEvent]) throws
  -> DividendEventMerge
{
  guard !incoming.isEmpty else {
    return DividendEventMerge(security: security, added: 0, removed: 0, changed: false)
  }
  let existing = security.events ?? []
  var current: [DividendIdentity: SecurityEvent] = [:]
  for event in existing where event.type == "DIVIDEND_PAYMENT" {
    let key = try dividendIdentity(event)
    guard current.updateValue(event, forKey: key) == nil else {
      throw PortfolioCalculationError.unsupported(
        "Doppelte bestehende Dividendenereignisse können nicht verlustfrei abgeglichen werden.")
    }
  }
  var incomingKeys: Set<DividendIdentity> = []
  var newEvents: [SecurityEvent] = []
  for event in incoming {
    let key = try dividendIdentity(event)
    guard incomingKeys.insert(key).inserted else {
      throw PortfolioCalculationError.unsupported(
        "Doppelte Dividendenereignisse im Anbieterergebnis können nicht verlustfrei abgeglichen werden."
      )
    }
    if current.removeValue(forKey: key) == nil {
      var newEvent = event
      newEvent.sourcePath = nil
      newEvents.append(newEvent)
    }
  }
  let removed = current.count
  var result = security
  if removed != 0 || !newEvents.isEmpty {
    var retained: [SecurityEvent] = []
    for event in existing {
      if event.type == "DIVIDEND_PAYMENT", current[try dividendIdentity(event)] != nil { continue }
      retained.append(event)
    }
    retained.append(contentsOf: newEvents)
    result.events = retained
  }
  return DividendEventMerge(
    security: result, added: newEvents.count, removed: removed,
    changed: removed != 0 || !newEvents.isEmpty)
}
