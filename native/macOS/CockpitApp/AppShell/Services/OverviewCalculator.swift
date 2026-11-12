import AppContracts
import AppInterface
import AppKit
import Combine
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import UniformTypeIdentifiers

@MainActor final class OverviewCalculator: ObservableObject {
  weak var model: FeatureModel?
  @Published var overview: Overview?
  @Published var marketDataFreshness: MarketDataFreshness?
  @Published var busy = false
  var calculation: Task<Void, Never>?
  private var databaseReady: Bool {
    model?.databaseReady ?? false
  }
  private var document: PortfolioDocument {
    get { model?.document ?? PortfolioDocument() }
    set { model?.document = newValue }
  }
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var options: OverviewOptions {
    model?.options ?? OverviewOptions(date: "1970-01-01")
  }
  private var reportScopeSelection: ReportScopeSelection {
    get { model?.reportScopeSelection ?? .client }
    set { model?.reportScopeSelection = newValue }
  }
  private var selection: AppSection {
    get { model?.selection ?? .overview }
    set { model?.selection = newValue }
  }
  private static func day(_ value: Date) -> String { ReportDate.day(value) }
  func cancelDocumentWork() {
    marketDataFreshness = nil
    calculation?.cancel()
    calculation = nil
    busy = false
  }
  func preparedReport(options override: OverviewOptions? = nil) throws -> PortfolioReportContext {
    try reportScopeSelection.prepare(in: document, options: override ?? options)
  }
  func refresh() {
    guard databaseReady else { return }
    calculation?.cancel()
    let snapshot = document
    let request = options
    let scope: ReportScopeSelection = selection == .overview ? .client : reportScopeSelection
    overview = nil
    marketDataFreshness = nil
    busy = true
    calculation = Task {
      let today = Self.day(Date())
      let worker = Task.detached(priority: .userInitiated) {
        Result {
          let context = try scope.prepare(in: snapshot, options: request)
          let overview = try calculateScopedOverview(context)
          let freshness = try calculateMarketDataFreshness(
            context.document, overview: overview, today: today)
          return (overview, freshness)
        }
      }
      let result = await withTaskCancellationHandler {
        await worker.value
      } onCancel: {
        worker.cancel()
      }
      guard !Task.isCancelled else { return }
      switch result {
      case .success(let value):
        overview = value.0
        marketDataFreshness = value.1
      case .failure(let failure): error = failure.localizedDescription
      }
      busy = false
    }
  }
}
