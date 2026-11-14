import AppContracts
import Foundation
import PortfolioCore

extension DashboardReportCache {
  func earningsList(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    guard let accounts = earningsAccounts(for: scope) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("This income data series is not yet supported.")))
    }
    let names = ledgerNames(document)
    let types = earningTypes(widget)
    let gross = widget.configuration["NET_GROSS"] == "GROSS"
    let rows = document.transactions.filter { row in
      let day = String(row.date.prefix(10))
      return row.ownerType == "account" && accounts.contains(row.ownerId)
        && types.contains(row.type) && day > interval.start && day <= interval.end
    }.sorted { $0.date > $1.date }
    var warnings: [String] = []
    var rowsByMonth: [String: [DashboardReportRow]] = [:]
    var sums: [String: Decimal] = [:]
    var unknown: Set<String> = []
    var monthsWithHiddenRows: Set<String> = []
    for row in rows {
      let day = String(row.date.prefix(10))
      let month = String(day.prefix(7))
      let subject =
        row.securityId.flatMap { names[$0] } ?? names[row.ownerId] ?? bookingLabel(row.type)
      let debit = row.type == "INTEREST_CHARGE"
      let converted: Decimal?
      if let net = WorkbenchFormat.decimal(row.amount) {
        if let charges = gross ? transactionDeductions(row) : 0 {
          let raw = gross ? net + (debit ? -charges : charges) : net
          converted = convertedMoney(debit ? -raw : raw, currency: row.currency, day: day)
        } else {
          converted = nil
          warnings.append(
            L10n.text(
              "Fees or taxes for %@ on %@ could not be valued in the transaction currency.",
              subject, day)
          )
        }
      } else {
        converted = nil
      }
      if let converted {
        sums[month, default: 0] += converted
      } else {
        unknown.insert(month)
        warnings.append(
          L10n.text("The transaction value in %@ on %@ could not be valued.", row.currency, day))
      }
      if row.securityId.map(hiddenSecurities.contains) == true {
        monthsWithHiddenRows.insert(month)
        continue
      }
      rowsByMonth[month, default: []].append(
        DashboardReportRow(
          title: "\(WorkbenchFormat.dayLabel(row.date)) · \(subject)",
          value: DashboardNumber(
            value: converted.map { NSDecimalNumber(decimal: $0).doubleValue },
            style: .currency(document.baseCurrency))))
    }
    let months = Set(sums.keys).union(unknown).sorted(by: >).map { month in
      DashboardEarningsMonth(
        month: month,
        total: unknown.contains(month)
          ? nil : NSDecimalNumber(decimal: sums[month] ?? 0).doubleValue,
        rows: rowsByMonth[month] ?? [], hasHiddenRows: monthsWithHiddenRows.contains(month))
    }
    let total =
      unknown.isEmpty ? NSDecimalNumber(decimal: sums.values.reduce(0, +)).doubleValue : nil
    return DashboardReportResult(
      report: .earnings(
        months, currency: document.baseCurrency, total: total,
        layout: widget.configuration["LAYOUT"] ?? "EXPAND_CURRENT_MONTH",
        currentMonth: String(WorkbenchFormat.iso(Date.now).prefix(7))), warnings: warnings)
  }


}
