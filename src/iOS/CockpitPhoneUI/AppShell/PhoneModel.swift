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

@MainActor final class PhoneModel: ObservableObject, DocumentSessionDelegate {
  let session: DocumentSession
  let bookings = BookingsStore()
  let imports = ImportStore()
  let planning: PlanningStore
  let planningNow: () -> Date
  let sampleURL: URL?
  let preview: Bool
  let showsPreviewHoldings: Bool
  let showsPreviewSecuritySelection: Bool
  let securitySearch: @Sendable (String, String, String?) async throws -> SecuritySearchResponse
  let reportSettings: ReportSettings
  let overviewCalculator = OverviewCalculator()
  let marketDataCoordinator: MarketDataCoordinator
  private var subscriptions: Set<AnyCancellable> = []
  let dividendDownloads: DividendDownloads
  let quoteDownloads: QuoteDownloads
  let ppAccount: PhonePPAccountSession
  var importTask: Task<Void, Never>?
  var didStart = false

  @Published var error: String?
  enum FileLoad {
    case portfolio, importFile

    var title: String {
      L10n.text(self == .portfolio ? "Opening portfolio…" : "Reading import file…")
    }
  }

  @Published var fileLoad: FileLoad?
  @Published var status = ""
  @Published var analyzing = false
  @Published var xmlRequest: DocumentSession.XMLImportRequest?
  @Published var importReview: PhoneImportReview?
  @Published var flexDraft: PhoneFlexDraft?
  @Published var hidden = false

  var selectedPortfolioId: String?
  var selection: AppSection = .overview
  var cancelDocumentOperations: (() -> Void)? { { [weak self] in
    self?.overviewCalculator.cancelDocumentWork()
    self?.marketDataCoordinator.cancelDocumentWork()
    self?.importTask?.cancel()
    self?.updating = false
    self?.analyzing = false
    self?.xmlRequest = nil
    self?.importReview = nil
    self?.flexDraft = nil
  } }

  init(directory: URL, sampleURL: URL?, preview: Bool = false, showsPreviewHoldings: Bool = false,
       showsPreviewSecuritySelection: Bool = false, reportPreferences: UserDefaults? = .standard,
       quoteDownloads: QuoteDownloads = QuoteDownloads(), valuationDate initialDate: Date? = nil,
       planningNow: @escaping () -> Date = { Date() },
       securitySearch: @escaping @Sendable (String, String, String?) async throws -> SecuritySearchResponse = {
         try await searchSecuritiesResponse(query: $0, provider: $1, apiKey: $2)
       },
       dividendDownloads: DividendDownloads = DividendDownloads(), ppAccount: PhonePPAccountSession? = nil,
       downloadRates: @escaping @MainActor () async throws -> [ExchangeRate] = { try await downloadECBRates() }) {
    self.dividendDownloads = dividendDownloads
    self.planningNow = planningNow
    planning = PlanningStore(now: planningNow)
    self.quoteDownloads = quoteDownloads
    self.securitySearch = securitySearch
    self.showsPreviewSecuritySelection = showsPreviewSecuritySelection
    let account = ppAccount ?? PhonePPAccountSession(preview: preview)
    self.ppAccount = account
    marketDataCoordinator = MarketDataCoordinator(authentication: account.authentication,
      quoteDownloads: quoteDownloads, dividendDownloads: dividendDownloads, policy: .phone,
      downloadRates: downloadRates)
    self.sampleURL = sampleURL
    self.preview = preview
    self.showsPreviewHoldings = showsPreviewHoldings
    reportSettings = ReportSettings(policy: .phone, preferences: preview ? nil : reportPreferences,
      today: initialDate ?? (preview ? (WorkbenchFormat.day("2025-06-30") ?? Date()) : Date()))
    session = DocumentSession(dataDirectory: directory, catalogDefaults: nil, runBackgroundWork: !preview)
    session.model = self
    session.didActivate = { [weak self] in
      guard let self, !isPreview else { return }
      marketDataCoordinator.updateQuotesAfterOpening()
    }
    bookings.model = session
    imports.model = session
    planning.model = session
    marketDataCoordinator.model = session
    marketDataCoordinator.persistActivity = { [session] activity in
      guard let url = session.activeDatabaseURL else { return }
      try? activity.save(database: url, directory: session.dataDirectory)
    }
    reportSettings.didChange = { [weak self] in self?.refresh() }
    session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
    reportSettings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
    overviewCalculator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
    marketDataCoordinator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
  }

  var document: PortfolioDocument { session.document }
  var stamp: DocumentStamp { DocumentStamp(session) }
  var options: OverviewOptions { reportSettings.options }
  var isReady: Bool { session.databaseReady }
  var isPreview: Bool { preview }

  func startPlanClock() { planning.startPlanClock() }
  func stopPlanClock() { planning.stopPlanClock() }
  func runDuePlans() { planning.runDuePlans() }
  func confirmLeavingDatabase() -> Bool { session.pendingImportDrafts.isEmpty }
  func saveMarketDataActivity() { marketDataCoordinator.saveMarketDataActivity() }
  func security(_ id: String?) -> Security? { document.securities.first { $0.id == id } }
  func owner(_ transaction: PortfolioCore.Transaction) -> String {
    transaction.ownerType == "account"
      ? document.accounts.first { $0.id == transaction.ownerId }?.name ?? "—"
      : document.portfolios.first { $0.id == transaction.ownerId }?.name ?? "—"
  }
}
