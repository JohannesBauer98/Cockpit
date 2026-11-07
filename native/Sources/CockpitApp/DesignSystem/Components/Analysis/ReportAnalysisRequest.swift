import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package struct ReportAnalysisRequest: Sendable {
  package let document: PortfolioDocument
  package let scope: ReportScopeSelection
  package let options: OverviewOptions

  package func prepare() throws -> PortfolioReportContext {
    try scope.prepare(in: document, options: options)
  }

  package init(document: PortfolioDocument, scope: ReportScopeSelection, options: OverviewOptions) {
    self.document = document
    self.scope = scope
    self.options = options
  }
}

package func reportOptionsWithStart(_ context: PortfolioReportContext) -> OverviewOptions {
  var options = context.options
  guard options.from == nil else { return options }
  let first = context.document.transactions.lazy.filter {
    contains($0, in: context)
  }
  .map { String($0.date.prefix(10)) }.filter { $0 <= options.date }.min()
  if let day = WorkbenchFormat.day(first ?? options.date) {
    options.from = WorkbenchFormat.calendar.date(byAdding: .day, value: -1, to: day)
      .map(WorkbenchFormat.iso)
  }
  return options
}

package func originalReportBooking(_ row: Transaction, in document: PortfolioDocument)
  -> Transaction?
{
  document.transactions.first { $0.id == row.id }
}

package func contains(_ row: Transaction, in context: PortfolioReportContext)
  -> Bool
{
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

package func calculateReport<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value)
  async throws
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
