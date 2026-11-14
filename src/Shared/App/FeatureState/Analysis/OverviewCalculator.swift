import AppContracts
import AppPresentation
import Combine
import Foundation
import PortfolioCore

@MainActor package final class OverviewCalculator: ObservableObject {
  @Published package var overview: Overview?
  @Published package var homeOverview: Overview?
  @Published package var homeError: String?
  @Published package var marketDataFreshness: MarketDataFreshness?
  @Published package var busy = false
  @Published package var error: String?
  package var didFail: (String) -> Void = { _ in }
  package private(set) var calculation: Task<Void, Never>?
  private let beforePublishing: (@MainActor () async -> Void)?
  private var requestID = UUID()
  private struct HomeQuery: Equatable {
    let stamp: DocumentStamp
    let options: OverviewOptions
  }
  private var completedHome: HomeQuery?
  private struct Output: Sendable {
    let report: Result<Overview, Error>
    let home: Result<Overview, Error>?
    let freshness: MarketDataFreshness?
  }

  package init(beforePublishing: (@MainActor () async -> Void)? = nil) {
    self.beforePublishing = beforePublishing
  }

  private func cancelCalculation() {
    requestID = UUID()
    calculation?.cancel()
    calculation = nil
    marketDataFreshness = nil
    busy = false
  }

  package func cancelDocumentWork() {
    cancelCalculation()
    completedHome = nil
    homeOverview = nil
    homeError = nil
  }

  package func refresh(document: PortfolioDocument, options: OverviewOptions, scope: ReportScopeSelection,
    today: String, synchronous: Bool = false, allowsMissingFreshness: Bool = false,
    includesClientOverview: Bool = false, cacheIdentity: DocumentStamp? = nil,
    transform: @escaping @Sendable (Overview, PortfolioDocument) -> Overview = { value, _ in value },
    isCurrent: @escaping @MainActor () -> Bool)
  {
    cancelCalculation()
    overview = nil
    error = nil
    let request = requestID
    let homeQuery = cacheIdentity.map { HomeQuery(stamp: $0, options: options) }
    let cachedHome = homeQuery != nil && completedHome == homeQuery ? homeOverview : nil
    if cachedHome == nil { homeOverview = nil; homeError = nil }
    let work: @Sendable () -> Output = {
      if includesClientOverview {
        // Retain the independent home/report results and cache introduced on main.
        let calculate: @Sendable (ReportScopeSelection) throws -> Overview = { selection in
          let context = try selection.prepare(in: document, options: options)
          return transform(try calculateScopedOverview(context), context.document)
        }
        let home = cachedHome.map(Result<Overview, Error>.success)
          ?? Result { try calculate(.client) }
        let report = scope == .client ? home : Result { try calculate(scope) }
        let freshness = try? calculateMarketDataFreshness(document, overview: home.get(), today: today)
        return Output(report: report, home: home, freshness: freshness)
      }
      do {
        let context = try scope.prepare(in: document, options: options)
        let value = try calculateScopedOverview(context)
        let freshness: MarketDataFreshness?
        if allowsMissingFreshness {
          freshness = try? calculateMarketDataFreshness(context.document, overview: value, today: today)
        } else {
          freshness = try calculateMarketDataFreshness(context.document, overview: value, today: today)
        }
        return Output(report: .success(transform(value, context.document)), home: nil, freshness: freshness)
      } catch {
        return Output(report: .failure(error), home: nil, freshness: nil)
      }
    }
    if synchronous {
      apply(work(), homeQuery: homeQuery)
      return
    }
    busy = true
    calculation = Task {
      let output: Output
      do { output = try await calculateReport(work) }
      catch { output = Output(report: .failure(error), home: nil, freshness: nil) }
      if let beforePublishing { await beforePublishing() }
      guard !Task.isCancelled, requestID == request else { return }
      busy = false
      guard isCurrent() else { return }
      apply(output, homeQuery: homeQuery)
    }
  }

  private func apply(_ output: Output, homeQuery: HomeQuery?) {
    marketDataFreshness = output.freshness
    if let home = output.home {
      completedHome = homeQuery
      homeOverview = try? home.get()
      if case .failure(let failure) = home { homeError = failure.localizedDescription }
    }
    switch output.report {
    case .success(let value): overview = value
    case .failure(let failure):
      error = failure.localizedDescription
      didFail(failure.localizedDescription)
    }
  }
}
