import AnalysisState
import AppContracts
import AppPresentation
import AppSession
import BookingsState
import Combine
import Foundation
import ImportsState
import MarketDataState
import PlanningState
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor extension PhoneModel {
  var homeOverview: Overview? { overviewCalculator.homeOverview }
  var homeReportError: String? { overviewCalculator.homeError }
  var overview: Overview? {
    get { overviewCalculator.overview }
    set { overviewCalculator.overview = newValue }
  }
  var reportError: String? {
    get { overviewCalculator.error }
    set { overviewCalculator.error = newValue }
  }
  var reporting: Bool {
    get { overviewCalculator.busy }
    set { overviewCalculator.busy = newValue }
  }
  var updating: Bool {
    get { marketDataCoordinator.exchangeRatesUpdating }
    set { marketDataCoordinator.exchangeRatesUpdating = newValue }
  }
  var quoteUpdating: Bool {
    get { marketDataCoordinator.quoteUpdating }
  }
  var quoteProgress: Int {
    get { marketDataCoordinator.quoteProgress }
  }
  var quoteTotal: Int {
    get { marketDataCoordinator.quoteTotal }
  }
  var quoteWarnings: [String] {
    get { marketDataCoordinator.quoteWarnings }
  }
  var quoteStatus: String? {
    get { marketDataCoordinator.quoteStatus }
  }
  var quoteSecurityIDs: Set<String> {
    get { marketDataCoordinator.quoteSecurityIDs }
  }
  var dividendUpdating: Bool {
    get { marketDataCoordinator.dividendUpdating }
  }
  var dividendProgress: Int {
    get { marketDataCoordinator.dividendProgress }
  }
  var dividendTotal: Int {
    get { marketDataCoordinator.dividendTotal }
  }
  var dividendWarnings: [String] {
    get { marketDataCoordinator.dividendWarnings }
  }
  var dividendStatus: String? {
    get { marketDataCoordinator.dividendStatus }
  }
  var period: ReportPeriod {
    get { reportSettings.period }
    set { reportSettings.period = newValue }
  }
  var valuationDate: Date {
    get { reportSettings.valuationDate }
    set { reportSettings.valuationDate = newValue }
  }
  var customStartDate: Date {
    get { reportSettings.customStartDate }
    set { reportSettings.customStartDate = newValue }
  }
  var costMethod: String {
    get { reportSettings.costMethod }
    set { reportSettings.costMethod = newValue }
  }
  var reportScopeSelection: ReportScopeSelection {
    get { reportSettings.reportScopeSelection }
    set { reportSettings.reportScopeSelection = newValue }
  }
  var marketDataActivity: MarketDataActivity {
    get { marketDataCoordinator.marketDataActivity }
    set { marketDataCoordinator.marketDataActivity = newValue }
  }
  var marketDataFreshness: MarketDataFreshness? {
    get { overviewCalculator.marketDataFreshness }
    set { overviewCalculator.marketDataFreshness = newValue }
  }
}
