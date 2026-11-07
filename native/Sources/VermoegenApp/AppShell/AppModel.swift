import AppContracts
import AppInterface
import AppKit
import Combine
import DesignSystem
import FeatureBookings
import FeatureImports
import FeaturePlanning
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import SwiftUI

@MainActor final class AppModel: FeatureModel {
  let documentSession: DocumentSession
  let marketDataCoordinator: MarketDataCoordinator
  let bookingsStore = BookingsStore()
  let fileDialogs = FileDialogs()
  let importStore = ImportStore()
  let overviewCalculator = OverviewCalculator()
  let ppAccountSession = PPAccountSession()
  let planningStore = PlanningStore()
  let reportSettings = ReportSettings()
  var subscriptions: Set<AnyCancellable> = []
  init(store: PortfolioStore, quoteDownloads: QuoteDownloads = QuoteDownloads()) {
    documentSession = DocumentSession(store: store)
    marketDataCoordinator = MarketDataCoordinator(authentication: ppAccountSession.ppAuthentication,
      quoteDownloads: quoteDownloads)
    super.init(session: ())
    connectServices()
    marketDataActivity = MarketDataActivity.load(
      database: store.url, directory: documentSession.dataDirectory)
    _ = reload()
  }
  convenience init() {
    if let path = ProcessInfo.processInfo.environment["VERMOEGEN_DATA_DIR"] ?? Bundle.main.object(
      forInfoDictionaryKey: "VermoegenDataDirectory") as? String
    {
      self.init(dataDirectory: URL(fileURLWithPath: path, isDirectory: true), catalogDefaults: nil,
        automaticQuotes: true)
    } else {
      let directory = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
          "Vermoegen", isDirectory: true)
      self.init(dataDirectory: directory, catalogDefaults: .standard, runBackgroundWork: true, automaticQuotes: true)
    }
  }

  init(dataDirectory: URL, catalogDefaults: UserDefaults?, runBackgroundWork: Bool = false,
    automaticQuotes: Bool = false, quoteDownloads: QuoteDownloads = QuoteDownloads())
  {
    documentSession = DocumentSession(
      dataDirectory: dataDirectory, catalogDefaults: catalogDefaults,
      runBackgroundWork: runBackgroundWork)
    marketDataCoordinator = MarketDataCoordinator(authentication: ppAccountSession.ppAuthentication,
      quoteDownloads: quoteDownloads)
    super.init(session: ())
    connectServices()
    if automaticQuotes {
      documentSession.didActivate = { [marketDataCoordinator] in
        marketDataCoordinator.updateQuotesAfterOpening()
      }
    }
    if runBackgroundWork {
      ppSignedIn = ppAccountSession.ppAuthentication.hasSession
      configuredQuoteProviders = Set(
        QuoteAPIProvider.allCases.filter(QuoteAPIKeyStore.contains).map(\.rawValue))
    }
  }
}
