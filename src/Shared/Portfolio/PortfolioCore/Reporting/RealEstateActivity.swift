import Foundation

/// A cash movement carries its owning property so the journal and its report
/// use the same filtered population and the same transaction-link validation.
public struct RealEstateMovement: Sendable {
  public let entry: RealEstateEntry
  public let currency: String
  public let share: Decimal

  public init(entry: RealEstateEntry, property: RealEstateProperty) {
    self.entry = entry
    self.currency = property.currency
    self.share = property.fraction
  }
}

public struct RealEstateCashTotals: Equatable, Sendable {
  public var income: Decimal = 0
  public var expenses: Decimal = 0
  public var interest: Decimal = 0
  public var principal: Decimal = 0
  public var drawdowns: Decimal?
  public var reserveMovements: Decimal = 0
  public var hasOperatingPayments = false
  public var net: Decimal { income - expenses - interest - principal }

  public static func financingPayments(
    _ properties: [RealEstateProperty], from start: String? = nil, through end: String,
    loanID: UUID? = nil, in document: PortfolioDocument
  ) -> Self? {
    let kinds: Set<RealEstateKind> = [.payment, .payoff, .constructionInterest]
    let movements = properties.flatMap { property in
      property.entries.lazy.filter { entry in
        kinds.contains(entry.kind) && !entry.planned && entry.day <= end
          && (start.map { entry.day >= $0 } ?? true)
          && (loanID.map { entry.relatedID == $0 } ?? true)
      }.map { RealEstateMovement(entry: $0, property: property) }
    }
    return aggregate(movements, in: document, bucketLength: 0)[""] ?? nil
  }

  /// Buckets use ISO day/month/year keys. A bucket without a valid link or FX
  /// rate is incomplete and must not be displayed as a known zero.
  public static func aggregate(
    _ rows: [RealEstateMovement], in document: PortfolioDocument, bucketLength: Int, includeReserves: Bool = false
  ) -> [String: RealEstateCashTotals?] {
    let relevant = rows.filter {
      !$0.entry.planned && ($0.entry.kind.isOperatingCashFlow || $0.entry.kind == .draw ||
        (includeReserves && $0.entry.kind == .reserve))
    }
    let buckets = Dictionary(grouping: relevant) { String($0.entry.day.prefix(max(0, bucketLength))) }
    let fx = try? PortfolioFX(document)
    return buckets.mapValues { movements -> RealEstateCashTotals? in
      var total = Self()
      for movement in movements {
        let entry = movement.entry
        guard entry.hasCurrentLink(in: document, currency: movement.currency),
          let cash = entry.cashAmount ?? entry.reserveCashAmount
        else { return nil }
        func convert(_ amount: Decimal) -> Decimal? {
          let share = amount * movement.share
          if movement.currency == document.baseCurrency { return share }
          guard let raw = try? fx?.convert(decimalString(share), from: movement.currency,
            to: document.baseCurrency, date: entry.day)
          else { return nil }
          return try? decimal(raw)
        }
        guard let amount = convert(cash) else { return nil }
        if entry.kind == .reserve {
          total.reserveMovements += amount
          continue
        }
        if entry.kind == .draw {
          total.drawdowns = (total.drawdowns ?? 0) + amount
          continue
        }
        total.hasOperatingPayments = true
        if amount >= 0 {
          total.income += amount
        } else {
          let repaysDebt = entry.kind == .payment || entry.kind == .payoff
          let interest: Decimal?
          if entry.kind == .constructionInterest { interest = -amount }
          else { interest = repaysDebt ? convert(entry.number("interest") ?? 0) : 0 }
          let principal: Decimal? = repaysDebt ? convert(entry.number("amount") ?? 0) : 0
          guard let interest, let principal else { return nil }
          total.interest += interest
          total.principal += principal
          total.expenses += -amount - interest - principal
        }
      }
      return total
    }
  }
}

public enum RealEstateCashFlowBasis: String, Sendable {
  case beforeTaxes, afterTaxes
}

public enum RealEstatePrincipalBasis: String, Sendable {
  case included, excluded
}

extension RealEstateProperty {
  /// Recorded operating cash before personal taxes. Drawdowns are financing
  /// proceeds. Reconcile the remaining flows using the plan's repayment basis.
  public func recordedPlanCashFlow(from start: String, through end: String,
    principal: RealEstatePrincipalBasis, in document: PortfolioDocument
  ) -> Decimal? {
    let rows = entries.filter {
      !$0.planned && $0.kind.isOperatingCashFlow && $0.day >= start && $0.day <= end
    }
    guard !rows.isEmpty else { return nil }
    var total: Decimal = 0
    for entry in rows {
      guard entry.hasCurrentLink(in: document, currency: currency), let cash = entry.cashAmount else { return nil }
      total += cash
      if principal == .excluded && (entry.kind == .payment || entry.kind == .payoff) {
        total += entry.number("amount") ?? 0
      }
    }
    return total * fraction
  }
}

public enum RealEstateEffectiveStatus: String, Sendable {
  case planned, upcoming, active, ended
}

extension RealEstateEntry {
  public func effectiveStatus(at day: String) -> RealEstateEffectiveStatus {
    if planned { return .planned }
    if self.day > day { return .upcoming }
    if let end = values["until"], end < day { return .ended }
    return .active
  }
}

public struct RealEstateRentPosition: Sendable {
  public let lease: RealEstateEntry
  public let baseRent: Decimal
  public let parking: Decimal
  public let utilities: Decimal
  public let received: Decimal?
  public var scheduled: Decimal { baseRent + parking + utilities }
  public var remaining: Decimal? { received.map { max(0, scheduled - $0) } }
  public var credit: Decimal? { received.map { max(0, $0 - scheduled) } }
  public let dueOn: String

  public static func monthly(
    _ month: String, through day: String, property: RealEstateProperty, in document: PortfolioDocument
  ) -> [Self] {
    let monthStart = month + "-01"
    guard day >= monthStart, let start = estateDate(monthStart),
      let next = estateCalendar.date(byAdding: .month, value: 1, to: start),
      let last = estateCalendar.date(byAdding: .day, value: -1, to: next)
    else { return [] }
    let monthEnd = estateDay(last)
    let monthNext = estateDay(next)
    let daysInMonth = estateDays(from: monthStart, to: monthNext)
    let adjustments = Dictionary(grouping: property.confirmed(.rentChange, through: monthEnd), by: \.relatedID)
    let receipts = Dictionary(grouping: property.confirmed(.rent, through: day).filter {
      ($0.values["period"] ?? String($0.day.prefix(7))) == month && $0.relatedID != nil
    }, by: \.relatedID)
    return property.confirmed(.lease, through: min(day, monthEnd))
      .filter { $0.values["until"].map { $0 >= monthStart } ?? true }
      .map { lease in
        let first = max(monthStart, lease.day)
        let end = min(monthEnd, lease.values["until"] ?? monthEnd)
        let changes = (adjustments[lease.id] ?? []).filter { $0.day >= lease.day && $0.day <= end }
        let boundaries = [first] + Set(changes.map(\.day).filter { $0 > first }).sorted()
          + [estateNextDay(end) ?? monthNext]
        let components = zip(boundaries, boundaries.dropFirst()).reduce(into: [Decimal](repeating: 0, count: 3)) { sums, range in
          let terms = changes.last { $0.day <= range.0 } ?? lease
          let fraction = Decimal(estateDays(from: range.0, to: range.1)) / Decimal(daysInMonth)
          for (index, key) in ["amount", "parking", "utilities"].enumerated() {
            sums[index] += (terms.number(key) ?? 0) * fraction
          }
        }
        let payments = receipts[lease.id] ?? []
        let requestedDay = NSDecimalNumber(decimal: lease.number("dueDay") ?? 1).intValue
        let due = max(first, month + String(format: "-%02d", min(daysInMonth, max(1, requestedDay))))
        return Self(lease: lease, baseRent: estateRound(components[0]), parking: estateRound(components[1]),
          utilities: estateRound(components[2]),
          received: payments.allSatisfy { $0.hasCurrentLink(in: document, currency: property.currency) }
            ? payments.compactMap(\.cashAmount).reduce(0, +) : nil, dueOn: due)
      }
  }
}

extension RealEstateProperty {
  /// Units with an active lease are rented. Explicit use distinguishes the
  /// remaining slots from legacy units whose use was never recorded.
  public func unitUse(_ unit: RealEstateEntry, at day: String) -> String {
    let status = unit.effectiveStatus(at: day)
    if status == .planned || status == .upcoming { return status.rawValue }
    let active = confirmed(.lease, through: day).contains {
      $0.relatedID == unit.id && ($0.values["until"].map { $0 >= day } ?? true)
    }
    if active { return "rented" }
    let vacancy = confirmed(.vacancy, through: day).contains {
      $0.relatedID == unit.id && ($0.values["until"].map { $0 >= day } ?? true)
    }
    if vacancy { return "vacant" }
    return unit.values["use"] ?? "unknown"
  }

  public var plannedConstructionEnd: String? {
    if let constructionCompletionDay, validDay(constructionCompletionDay) { return constructionCompletionDay }
    let input = sourceSheets?.first { $0.id == "Eingaben" }
    guard let raw = input?.rows.first(where: { $0.id == 7 })?.cells["C7"],
      let serial = Int(raw), (61...100_000).contains(serial)
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    guard let epoch = calendar.date(from: DateComponents(year: 1899, month: 12, day: 30)),
      let date = calendar.date(byAdding: .day, value: serial, to: epoch)
    else { return nil }
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  /// Cached year-end results from the known workbook template. Prefer explicit
  /// planning records when the user has entered their own figures.
  public func workbookConstructionInterest(year: String) -> (bank: Decimal?, kfw: Decimal?, commitment: Decimal?) {
    guard let sheet = sourceSheets?.first(where: { $0.id == "Jahres-Cashflow" }),
      let heading = sheet.rows.first(where: { $0.id == 3 }),
      let address = heading.cells.keys.sorted().first(where: { heading.cells[$0] == year })
    else { return (nil, nil, nil) }
    let column = String(address.dropLast())
    func value(_ row: Int) -> Decimal? {
      guard let raw = sheet.rows.first(where: { $0.id == row })?.cells[column + String(row)],
        let amount = try? decimal(raw) else { return nil }
      return -amount
    }
    let commitment = value(13).flatMap { bank in value(14).map { bank + $0 } }
    return (value(15), value(16), commitment)
  }
}
