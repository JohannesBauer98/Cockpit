import AppContracts
import AppPresentation
import Combine
import Foundation
import PortfolioCore

@MainActor package final class OverviewCalculator: ObservableObject {
  @Published package var overview: Overview?
  @Published package var marketDataFreshness: MarketDataFreshness?
  @Published package var busy = false
  @Published package var error: String?
  package var didFail: (String) -> Void = { _ in }
  private var calculation: Task<Void, Never>?
  private var requestID = UUID()

  package init() {}

  package func cancelDocumentWork() {
    requestID = UUID()
    calculation?.cancel()
    calculation = nil
    marketDataFreshness = nil
    busy = false
  }

  package func refresh(document: PortfolioDocument, options: OverviewOptions, scope: ReportScopeSelection,
    today: String, synchronous: Bool = false, allowsMissingFreshness: Bool = false,
    transform: @escaping @Sendable (Overview, PortfolioDocument) -> Overview = { value, _ in value },
    isCurrent: @escaping @MainActor () -> Bool)
  {
    cancelDocumentWork()
    overview = nil
    error = nil
    let request = requestID
    let work: @Sendable () throws -> (Overview, MarketDataFreshness?) = {
      let context = try scope.prepare(in: document, options: options)
      let value = try calculateScopedOverview(context)
      let freshness: MarketDataFreshness?
      if allowsMissingFreshness {
        freshness = try? calculateMarketDataFreshness(context.document, overview: value, today: today)
      } else {
        freshness = try calculateMarketDataFreshness(context.document, overview: value, today: today)
      }
      return (transform(value, context.document), freshness)
    }
    if synchronous {
      apply(Result { try work() })
      return
    }
    busy = true
    calculation = Task {
      let result: Result<(Overview, MarketDataFreshness?), Error>
      do { result = .success(try await calculateReport(work)) }
      catch { result = .failure(error) }
      guard !Task.isCancelled, requestID == request else { return }
      busy = false
      guard isCurrent() else { return }
      apply(result)
    }
  }

  private func apply(_ result: Result<(Overview, MarketDataFreshness?), Error>) {
    switch result {
    case .success(let value):
      overview = value.0
      marketDataFreshness = value.1
    case .failure(let failure):
      error = failure.localizedDescription
      didFail(failure.localizedDescription)
    }
  }
}
