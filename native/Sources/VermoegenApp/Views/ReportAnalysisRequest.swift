import Foundation
import PortfolioCore

struct ReportAnalysisRequest: Sendable {
  let document: PortfolioDocument
  let scope: ReportScopeSelection
  let options: OverviewOptions

  func prepare() throws -> PortfolioReportContext {
    try scope.prepare(in: document, options: options)
  }
}

func reportOptionsWithStart(_ context: PortfolioReportContext) -> OverviewOptions {
  var options = context.options
  guard options.from == nil else { return options }
  let first = context.document.transactions.lazy.filter { contains($0, in: context) }
    .map { String($0.date.prefix(10)) }.filter { $0 <= options.date }.min()
  if let day = WorkbenchFormat.day(first ?? options.date) {
    options.from = WorkbenchFormat.calendar.date(byAdding: .day, value: -1, to: day)
      .map(WorkbenchFormat.iso)
  }
  return options
}

func reportIncomeBookings(_ context: PortfolioReportContext) -> [Transaction] {
  let options = context.options
  return context.document.transactions.filter { row in
    let date = String(row.date.prefix(10))
    return row.ownerType == "account" && contains(row, in: context)
      && ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"].contains(row.type)
      && date <= options.date && options.from.map { date > $0 } != false
  }
}

func originalReportBooking(_ row: Transaction, in document: PortfolioDocument) -> Transaction? {
  document.transactions.first { $0.id == row.id }
}

private func contains(_ row: Transaction, in context: PortfolioReportContext) -> Bool {
  if let account = context.options.accountId {
    return row.ownerType == "account" && row.ownerId == account
  }
  if let portfolio = context.options.portfolioId {
    if row.ownerType == "portfolio" { return row.ownerId == portfolio }
    return context.options.includeReferenceAccount
      && row.ownerId == context.document.portfolios.first { $0.id == portfolio }?.referenceAccountId
  }
  return true
}

func calculateReport<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws
  -> Value
{
  let task = Task.detached(priority: .userInitiated, operation: work)
  return try await withTaskCancellationHandler {
    let value = try await task.value
    try Task.checkCancellation()
    return value
  } onCancel: {
    task.cancel()
  }
}
