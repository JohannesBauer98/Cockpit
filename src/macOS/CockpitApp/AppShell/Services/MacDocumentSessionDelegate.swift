import AppContracts
import AppInterface
import AppSession
import PlanningState
import PortfolioCore
import PortfolioMarketData

/// Binds the portable document session to the Mac composition's feature interface.
@MainActor final class MacDocumentSessionDelegate: DocumentSessionDelegate {
  weak var model: FeatureModel?
  weak var planning: PlanningStore?

  var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  var status: String {
    get { model?.status ?? "" }
    set { model?.status = newValue }
  }
  var marketDataActivity: MarketDataActivity {
    get { model?.marketDataActivity ?? MarketDataActivity() }
    set { model?.marketDataActivity = newValue }
  }
  var marketDataFreshness: MarketDataFreshness? {
    get { model?.marketDataFreshness }
    set { model?.marketDataFreshness = newValue }
  }
  var overview: Overview? {
    get { model?.overview }
    set { model?.overview = newValue }
  }
  var reportScopeSelection: ReportScopeSelection {
    get { model?.reportScopeSelection ?? .client }
    set { model?.reportScopeSelection = newValue }
  }
  var selectedPortfolioId: String? {
    get { model?.selectedPortfolioId }
    set { model?.selectedPortfolioId = newValue }
  }
  var selection: AppSection {
    get { model?.selection ?? .overview }
    set { model?.selection = newValue }
  }
  var cancelDocumentOperations: (() -> Void)? { model?.cancelDocumentOperations }
  func startPlanClock() { planning?.startPlanClock() }
  func stopPlanClock() { planning?.stopPlanClock() }
  func confirmLeavingDatabase() -> Bool { model?.confirmLeavingDatabase() ?? false }
  func refresh() { model?.refresh() }
  func updateExchangeRates() { model?.updateExchangeRates() }
  func saveMarketDataActivity() { model?.saveMarketDataActivity() }
  func runDuePlans() { planning?.runDuePlans() }
}
