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
  func refresh() {
    guard isReady else {
      overviewCalculator.cancelDocumentWork()
      reportError = nil
      overview = nil
      return
    }
    let expected = stamp
    overviewCalculator.refresh(document: document, options: options, scope: reportScopeSelection,
      today: preview ? options.date : quoteDownloads.today(), synchronous: preview,
      allowsMissingFreshness: true, includesClientOverview: true, cacheIdentity: expected,
      transform: phoneOverviewWithRankedHoldings,
      isCurrent: { [weak self] in
        guard let self else { return false }
        return isReady && stamp == expected
      })
  }

}
