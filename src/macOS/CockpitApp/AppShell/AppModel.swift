import MarketDataState
import AppSession
import AppContracts
import AppInterface
import AppKit
import Combine
import DesignSystem
import BookingsState
import ImportsState
import PlanningState
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import SwiftUI

@MainActor final class AppModel: FeatureModel {
  let documentSession: DocumentSession
  let documentSessionDelegate = MacDocumentSessionDelegate()
  let marketDataCoordinator: MarketDataCoordinator
  let bookingsStore = BookingsStore()
  let fileDialogs = FileDialogs()
  let importStore = ImportStore()
  let overviewCalculator = OverviewCalculator()
  let ppAccountSession = PPAccountSession()
  let planningStore = PlanningStore()
  let reportSettings = ReportSettings()
  var subscriptions: Set<AnyCancellable> = []

  @available(*, unavailable, message: "Create an app model with a store or data directory.")
  override init(session: Void) {
    fatalError("AppModel requires a document session.")
  }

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
  static func live() -> AppModel {
    if let path = ProcessInfo.processInfo.environment["COCKPIT_DATA_DIR"] ?? Bundle.main.object(
      forInfoDictionaryKey: "CockpitDataDirectory") as? String
    {
      return AppModel(dataDirectory: URL(fileURLWithPath: path, isDirectory: true), catalogDefaults: nil,
        automaticQuotes: true)
    } else {
      let directory = AppIdentity.dataDirectory(in: FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0])
      return AppModel(dataDirectory: directory, catalogDefaults: .standard, runBackgroundWork: true, automaticQuotes: true)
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
