import AppContracts
import AppKit
import Combine
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

/// Compatibility environment for existing screens. New feature state uses DocumentReading/Editing.
/// Session implementation is supplied by AppShell through these callbacks.
@MainActor open class FeatureModel: ObservableObject, DocumentEditing {
  @Published package var selection: AppSection = .overview {
    didSet { selectionChanged?(oldValue, selection) }
  }
  @Published package var error: String?
  @Published package var status = L10n.text("No portfolio open")
  package var selectionChanged: ((AppSection, AppSection) -> Void)?
  package init(session: Void) {}
  package var cancelDocumentOperations: (() -> Void)?
  package var readHasPendingImportDrafts: (() -> Bool)?
  package var hasPendingImportDrafts: Bool { readHasPendingImportDrafts?() ?? false }
  package var prepareBackup: (() -> DatabaseBackupRequest?)?
  package var readDocument: (() -> PortfolioDocument)?
  package var writeDocument: ((PortfolioDocument) -> Void)?
  package var document: PortfolioDocument {
    get { readDocument?() ?? PortfolioDocument() }
    set { writeDocument?(newValue) }
  }
  package var readProjectName: (() -> String)?
  package var projectName: String {
    readProjectName?() ?? ""
  }
  package var readDocumentIdentity: (() -> UUID)?
  package var documentIdentity: UUID {
    readDocumentIdentity?() ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
  }
  package var readLinkedFileStatus: (() -> String?)?
  package var linkedFileStatus: String? { readLinkedFileStatus?() }
  package var readPortfolioWritePhase: (() -> PortfolioWritePhase?)?
  package var portfolioWritePhase: PortfolioWritePhase? { readPortfolioWritePhase?() }
  package var isSavingPortfolio: Bool {
    if case .saving? = portfolioWritePhase { return true }
    return false
  }
  package var readCanRetryLinkedWrite: (() -> Bool)?
  package var canRetryLinkedWrite: Bool { readCanRetryLinkedWrite?() ?? false }
  package var handleRetryLinkedWrite: (() -> Void)?
  package func retryLinkedWrite() { handleRetryLinkedWrite?() }
  package var readActiveDatabaseURL: (() -> URL?)?
  package var activeDatabaseURL: URL? {
    readActiveDatabaseURL?()
  }
  package var readDatabaseReady: (() -> Bool)?
  package var readIsOpeningDatabase: (() -> Bool)?
  package var isOpeningDatabase: Bool { readIsOpeningDatabase?() ?? false }
  package var databaseReady: Bool {
    readDatabaseReady?() ?? false
  }
  package var readRecentPortfolios: (() -> [RecentPortfolio])?
  package var recentPortfolios: [RecentPortfolio] {
    readRecentPortfolios?() ?? []
  }
  package var readHistory: (() -> [HistoryEntry])?
  package var writeHistory: (([HistoryEntry]) -> Void)?
  package var history: [HistoryEntry] {
    get { readHistory?() ?? [] }
    set { writeHistory?(newValue) }
  }
  package var readRedoAvailable: (() -> Bool)?
  package var writeRedoAvailable: ((Bool) -> Void)?
  package var redoAvailable: Bool {
    get { readRedoAvailable?() ?? false }
    set { writeRedoAvailable?(newValue) }
  }
  package var readDataDirectory: (() -> URL)?
  package var dataDirectory: URL {
    readDataDirectory?() ?? FileManager.default.temporaryDirectory
  }
  package var readDocumentRevision: (() -> Int64)?
  package var documentRevision: Int64 {
    readDocumentRevision?() ?? 0
  }
  package var readValuationDate: (() -> Date)?
  package var writeValuationDate: ((Date) -> Void)?
  package var valuationDate: Date {
    get { readValuationDate?() ?? Date() }
    set { writeValuationDate?(newValue) }
  }
  package var readCustomStartDate: (() -> Date)?
  package var writeCustomStartDate: ((Date) -> Void)?
  package var customStartDate: Date {
    get { readCustomStartDate?() ?? Date() }
    set { writeCustomStartDate?(newValue) }
  }
  package var readPeriod: (() -> ReportPeriod)?
  package var writePeriod: ((ReportPeriod) -> Void)?
  package var period: ReportPeriod {
    get { readPeriod?() ?? .year }
    set { writePeriod?(newValue) }
  }
  package var readReportScopeSelection: (() -> ReportScopeSelection)?
  package var writeReportScopeSelection: ((ReportScopeSelection) -> Void)?
  package var reportScopeSelection: ReportScopeSelection {
    get { readReportScopeSelection?() ?? .client }
    set { writeReportScopeSelection?(newValue) }
  }
  package var readCostMethod: (() -> String)?
  package var writeCostMethod: ((String) -> Void)?
  package var costMethod: String {
    get { readCostMethod?() ?? "" }
    set { writeCostMethod?(newValue) }
  }
  package var readOptions: (() -> OverviewOptions)?
  package var options: OverviewOptions {
    readOptions?() ?? OverviewOptions(date: "1970-01-01")
  }
  package var readOverview: (() -> Overview?)?
  package var writeOverview: ((Overview?) -> Void)?
  package var overview: Overview? {
    get { readOverview?() }
    set { writeOverview?(newValue) }
  }
  package var readMarketDataFreshness: (() -> MarketDataFreshness?)?
  package var writeMarketDataFreshness: ((MarketDataFreshness?) -> Void)?
  package var marketDataFreshness: MarketDataFreshness? {
    get { readMarketDataFreshness?() }
    set { writeMarketDataFreshness?(newValue) }
  }
  package var readBusy: (() -> Bool)?
  package var writeBusy: ((Bool) -> Void)?
  package var busy: Bool {
    get { readBusy?() ?? false }
    set { writeBusy?(newValue) }
  }
  package var readMarketDataActivity: (() -> MarketDataActivity)?
  package var writeMarketDataActivity: ((MarketDataActivity) -> Void)?
  package var marketDataActivity: MarketDataActivity {
    get { readMarketDataActivity?() ?? MarketDataActivity() }
    set { writeMarketDataActivity?(newValue) }
  }
  package var readQuoteWarnings: (() -> [String])?
  package var writeQuoteWarnings: (([String]) -> Void)?
  package var quoteWarnings: [String] {
    get { readQuoteWarnings?() ?? [] }
    set { writeQuoteWarnings?(newValue) }
  }
  package var readQuoteUpdating: (() -> Bool)?
  package var writeQuoteUpdating: ((Bool) -> Void)?
  package var quoteUpdating: Bool {
    get { readQuoteUpdating?() ?? false }
    set { writeQuoteUpdating?(newValue) }
  }
  package var readQuoteProgress: (() -> Int)?
  package var writeQuoteProgress: ((Int) -> Void)?
  package var quoteProgress: Int {
    get { readQuoteProgress?() ?? 0 }
    set { writeQuoteProgress?(newValue) }
  }
  package var readQuoteTotal: (() -> Int)?
  package var writeQuoteTotal: ((Int) -> Void)?
  package var quoteTotal: Int {
    get { readQuoteTotal?() ?? 0 }
    set { writeQuoteTotal?(newValue) }
  }
  package var readConfiguredQuoteProviders: (() -> Set<String>)?
  package var writeConfiguredQuoteProviders: ((Set<String>) -> Void)?
  package var configuredQuoteProviders: Set<String> {
    get { readConfiguredQuoteProviders?() ?? [] }
    set { writeConfiguredQuoteProviders?(newValue) }
  }
  package var readDividendUpdating: (() -> Bool)?
  package var writeDividendUpdating: ((Bool) -> Void)?
  package var dividendUpdating: Bool {
    get { readDividendUpdating?() ?? false }
    set { writeDividendUpdating?(newValue) }
  }
  package var readDividendProgress: (() -> Int)?
  package var writeDividendProgress: ((Int) -> Void)?
  package var dividendProgress: Int {
    get { readDividendProgress?() ?? 0 }
    set { writeDividendProgress?(newValue) }
  }
  package var readDividendTotal: (() -> Int)?
  package var writeDividendTotal: ((Int) -> Void)?
  package var dividendTotal: Int {
    get { readDividendTotal?() ?? 0 }
    set { writeDividendTotal?(newValue) }
  }
  package var readDividendWarnings: (() -> [String])?
  package var writeDividendWarnings: (([String]) -> Void)?
  package var dividendWarnings: [String] {
    get { readDividendWarnings?() ?? [] }
    set { writeDividendWarnings?(newValue) }
  }
  package var readExchangeRatesUpdating: (() -> Bool)?
  package var writeExchangeRatesUpdating: ((Bool) -> Void)?
  package var exchangeRatesUpdating: Bool {
    get { readExchangeRatesUpdating?() ?? false }
    set { writeExchangeRatesUpdating?(newValue) }
  }
  package var readPpSignedIn: (() -> Bool)?
  package var writePpSignedIn: ((Bool) -> Void)?
  package var ppSignedIn: Bool {
    get { readPpSignedIn?() ?? false }
    set { writePpSignedIn?(newValue) }
  }
  package var readPpSigningIn: (() -> Bool)?
  package var writePpSigningIn: ((Bool) -> Void)?
  package var ppSigningIn: Bool {
    get { readPpSigningIn?() ?? false }
    set { writePpSigningIn?(newValue) }
  }
  package var readPortfolioWindow: (() -> NSWindow?)?
  package var writePortfolioWindow: ((NSWindow?) -> Void)?
  package var portfolioWindow: NSWindow? {
    get { readPortfolioWindow?() }
    set { writePortfolioWindow?(newValue) }
  }
  package var selectedPortfolioId: String? {
    get {
      if case .portfolio(let id) = reportScopeSelection { return id }
      return nil
    }
    set { reportScopeSelection = newValue.map(ReportScopeSelection.portfolio) ?? .client }
  }
  package var reportScopeTitle: String { reportScopeSelection.title(in: document) }
  package var handlePreparedReport: ((OverviewOptions?) throws -> PortfolioReportContext)?
  package func preparedReport(options override: OverviewOptions? = nil) throws
    -> PortfolioReportContext
  {
    if let action = handlePreparedReport { return try action(override) }
    return try reportScopeSelection.prepare(in: document, options: override ?? options)
  }
  package static func day(_ value: Date) -> String { ReportDate.day(value) }
  package var handleStartPlanClock: (() -> Void)?
  package func startPlanClock() { handleStartPlanClock?() }
  package var handleStopPlanClock: (() -> Void)?
  package func stopPlanClock() { handleStopPlanClock?() }
  package var handleSetPendingImportDraft: ((Bool, UUID, UUID) -> Void)?
  package func setPendingImportDraft(_ pending: Bool, source: UUID, for identity: UUID) {
    handleSetPendingImportDraft?(pending, source, identity)
  }
  package var handleConfirmLeavingDatabase: (() -> Bool)?
  package func confirmLeavingDatabase() -> Bool { handleConfirmLeavingDatabase?() ?? false }
  package var handleCloseDatabase: (() -> Void)?
  package func closeDatabase() { handleCloseDatabase?() }
  package var handleEndDatabaseSession: (() -> Void)?
  package func endDatabaseSession() { handleEndDatabaseSession?() }
  package var handleRemoveRecentPortfolio: ((RecentPortfolio) -> Void)?
  package func removeRecentPortfolio(_ entry: RecentPortfolio) {
    handleRemoveRecentPortfolio?(entry)
  }
  package var handleOpenDatabase: (@MainActor (URL, RecentPortfolio?) async -> Void)?
  package func openDatabase(_ url: URL, replacing entry: RecentPortfolio? = nil) async {
    await handleOpenDatabase?(url, entry)
  }
  package var handleChooseOpenDatabase: (() -> Void)?
  package func chooseOpenDatabase() { handleChooseOpenDatabase?() }
  package var handleChooseReplacementDatabase: ((RecentPortfolio?) -> Void)?
  package func chooseOpenDatabase(replacing entry: RecentPortfolio?) {
    handleChooseReplacementDatabase?(entry)
  }
  package var handleChooseNewDatabase: (() -> Void)?
  package func chooseNewDatabase() { handleChooseNewDatabase?() }
  package var handleCreateDatabase: ((URL) async -> Void)?
  package func createDatabase(_ url: URL) async { await handleCreateDatabase?(url) }
  package var handleReload: (() -> Bool)?
  @discardableResult package func reload() -> Bool { handleReload?() ?? false }
  package var handleRefresh: (() -> Void)?
  package func refresh() { handleRefresh?() }
  package var handleSaveDocument: ((PortfolioDocument, String, String?) -> Bool)?
  @discardableResult package func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung", statusMessage: String? = nil
  ) -> Bool { handleSaveDocument?(updated, description, statusMessage) ?? false }
  package var handleSaveDocumentInBackground: ((PortfolioDocument, String, String?, DocumentStamp) async -> Bool)?
  @discardableResult package func saveDocumentInBackground(
    _ updated: PortfolioDocument, description: String, statusMessage: String? = nil, expected: DocumentStamp
  ) async -> Bool {
    await handleSaveDocumentInBackground?(updated, description, statusMessage, expected) ?? false
  }
  package var handleUpdateDocument:
    ((String, String?, (inout PortfolioDocument) throws -> Void) -> Bool)?
  @discardableResult package func updateDocument(
    _ description: String = "Änderung", statusMessage: String? = nil,
    _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool {
    withoutActuallyEscaping(edit) { action in
      handleUpdateDocument?(description, statusMessage, action) ?? false
    }
  }
  package var handleSaveTransaction:
    ((PortfolioCore.Transaction, String?, String?, String?) -> Bool)?
  package var handleSaveTransactionInBackground:
    ((PortfolioCore.Transaction, String?, String?, String?) async -> Bool)?
  package func saveTransactionInBackground(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) async -> Bool {
    await handleSaveTransactionInBackground?(transaction, peerAccountId, targetOwnerId, targetAmount) ?? false
  }
  @discardableResult package func saveTransaction(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) -> Bool {
    handleSaveTransaction?(transaction, peerAccountId, targetOwnerId, targetAmount) ?? false
  }
  package var handleDeleteTransaction: ((String) -> Bool)?
  package var handleDeleteTransactionInBackground: ((String) async -> Bool)?
  package func deleteTransactionInBackground(_ id: String) async -> Bool {
    await handleDeleteTransactionInBackground?(id) ?? false
  }
  @discardableResult package func deleteTransaction(_ id: String) -> Bool {
    handleDeleteTransaction?(id) ?? false
  }
  package var handleCommitDeliveryReversal: ((DeliveryReversalPreview, DocumentStamp) -> Bool)?
  @discardableResult package func commitDeliveryReversal(
    _ preview: DeliveryReversalPreview, expected: DocumentStamp
  ) -> Bool { handleCommitDeliveryReversal?(preview, expected) ?? false }
  package var handleDeleteTransactions: ((Set<String>, UUID, Int64) -> Bool)?
  package var handleDeleteTransactionsInBackground: ((Set<String>, DocumentStamp) async -> Bool)?
  package func deleteTransactionsInBackground(_ ids: Set<String>, expected: DocumentStamp) async -> Bool {
    await handleDeleteTransactionsInBackground?(ids, expected) ?? false
  }
  @discardableResult package func deleteTransactions(
    _ ids: Set<String>, expectedIdentity: UUID, expectedRevision: Int64
  ) -> Bool { handleDeleteTransactions?(ids, expectedIdentity, expectedRevision) ?? false }
  package var handleUndo: (() -> Void)?
  package func undo() { handleUndo?() }
  package var handleRedo: (() -> Void)?
  package func redo() { handleRedo?() }
  package var handleMoveHistoryInBackground: ((Bool) async -> Void)?
  package func moveHistoryInBackground(redo: Bool) async { await handleMoveHistoryInBackground?(redo) }
  package var handleRequireCurrentDocument: ((DocumentStamp) -> Bool)?
  package func requireCurrentDocument(_ stamp: DocumentStamp) -> Bool {
    handleRequireCurrentDocument?(stamp) ?? false
  }
  package var handleCommitReplacement: ((PortfolioDocument, String, String, DocumentStamp) -> Bool)?
  @discardableResult package func commitReplacement(
    _ replacement: PortfolioDocument, name: String, description: String,
    expected: DocumentStamp
  ) -> Bool { handleCommitReplacement?(replacement, name, description, expected) ?? false }
  package var handleCommitReplacementInBackground: ((PortfolioDocument, String, String, DocumentStamp) async -> Bool)?
  @discardableResult package func commitReplacementInBackground(
    _ replacement: PortfolioDocument, name: String, description: String, expected: DocumentStamp
  ) async -> Bool {
    await handleCommitReplacementInBackground?(replacement, name, description, expected) ?? false
  }
  package var handleImportXML: ((URL) -> Void)?
  package func importXML(_ url: URL) { handleImportXML?(url) }
  package var handleImportXMLInBackground: ((URL, DocumentStamp) async -> Void)?
  package func importXMLInBackground(_ url: URL, expected: DocumentStamp) async {
    await handleImportXMLInBackground?(url, expected)
  }
  package var handleExportXML: ((URL) -> Void)?
  package func exportXML(_ url: URL) { handleExportXML?(url) }
  package var handleChooseImport: (() -> Void)?
  package func chooseImport() { handleChooseImport?() }
  package var handleChooseExport: (() -> Void)?
  package func chooseExport() { handleChooseExport?() }
  package var handleChooseBackup: (() -> Void)?
  package func chooseBackup() { handleChooseBackup?() }
  package var handleChooseRestore: (() -> Void)?
  package func chooseRestore() { handleChooseRestore?() }
  package var handleChooseRestoreForDocument: ((DocumentStamp) -> Void)?
  package func chooseRestore(expected stamp: DocumentStamp) {
    handleChooseRestoreForDocument?(stamp)
  }
  package var handleUpdateExchangeRates: (() -> Void)?
  package func updateExchangeRates() { handleUpdateExchangeRates?() }
  package var handleUpdateSecurityQuotes: ((String, QuoteUpdateMode) -> Void)?
  package func updateQuotes(securityId: String, mode: QuoteUpdateMode = .both) {
    handleUpdateSecurityQuotes?(securityId, mode)
  }
  package var handleUpdateSelectionQuotes: ((Set<String>, QuoteUpdateMode) -> Void)?
  package func updateQuotes(securityIds: Set<String>, mode: QuoteUpdateMode = .both) {
    handleUpdateSelectionQuotes?(securityIds, mode)
  }
  package var handleUpdateAllQuotes: (() -> Void)?
  package func updateAllQuotes() { handleUpdateAllQuotes?() }
  package var handleUpdateAllQuotesWithMode: ((QuoteUpdateMode) -> Void)?
  package func updateAllQuotes(mode: QuoteUpdateMode) { handleUpdateAllQuotesWithMode?(mode) }
  package var handleCancelQuoteUpdate: (() -> Void)?
  package func cancelQuoteUpdate() { handleCancelQuoteUpdate?() }
  package var handleSaveMarketDataActivity: (() -> Void)?
  package func saveMarketDataActivity() { handleSaveMarketDataActivity?() }
  package var handleCancelDividendUpdate: (() -> Void)?
  package func cancelDividendUpdate() { handleCancelDividendUpdate?() }
  package var handleUpdateDividends: ((Set<String>?) -> Void)?
  package func updateDividends(securityIds: Set<String>? = nil) {
    handleUpdateDividends?(securityIds)
  }
  package var handleSignInToPP: (() -> Void)?
  package func signInToPP() { handleSignInToPP?() }
  package var handleSaveQuoteAPIKey: ((String, QuoteAPIProvider) -> Bool)?
  @discardableResult package func saveQuoteAPIKey(_ key: String, provider: QuoteAPIProvider) -> Bool
  { handleSaveQuoteAPIKey?(key, provider) ?? false }
  package var handleCancelPPSignIn: (() -> Void)?
  package func cancelPPSignIn() { handleCancelPPSignIn?() }
  package var handleSignOutOfPP: (() -> Void)?
  package func signOutOfPP() { handleSignOutOfPP?() }
  package var handleRunDuePlans: (() -> Void)?
  package func runDuePlans() { handleRunDuePlans?() }
  package var handleDuplicateImportIds: ((ImportPreview) -> Set<String>)?
  package func duplicateImportIds(_ preview: ImportPreview) -> Set<String> {
    handleDuplicateImportIds?(preview) ?? []
  }
  package var handleCommitSecurityCSV: ((SecurityCSVPreview, Int64, UUID) -> Bool)?
  package var handleCommitSecurityCSVInBackground: ((SecurityCSVPreview, DocumentStamp) async -> Bool)?
  package func commitSecurityCSVInBackground(_ preview: SecurityCSVPreview, expected: DocumentStamp) async -> Bool {
    await handleCommitSecurityCSVInBackground?(preview, expected) ?? false
  }
  @discardableResult package func commitSecurityCSV(
    _ preview: SecurityCSVPreview, expectedRevision: Int64, expectedIdentity: UUID
  ) -> Bool { handleCommitSecurityCSV?(preview, expectedRevision, expectedIdentity) ?? false }
  package var handleCommitPositionCSV: ((PositionCSVPreview, Set<String>, Int64, UUID) -> Bool)?
  package var handleCommitPositionCSVInBackground: ((PositionCSVPreview, Set<String>, DocumentStamp) async -> Bool)?
  package func commitPositionCSVInBackground(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String>, expected: DocumentStamp
  ) async -> Bool {
    await handleCommitPositionCSVInBackground?(preview, includingDuplicates, expected) ?? false
  }
  @discardableResult package func commitPositionCSV(
    _ preview: PositionCSVPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    handleCommitPositionCSV?(preview, includingDuplicates, expectedRevision, expectedIdentity)
      ?? false
  }
  package var handleCommitImport: ((ImportPreview, Set<String>, Int64, UUID) -> Bool)?
  package var handleCommitImportInBackground: ((ImportPreview, Set<String>, DocumentStamp) async -> Bool)?
  package func commitImportInBackground(
    _ preview: ImportPreview, includingDuplicates: Set<String>, expected: DocumentStamp
  ) async -> Bool {
    await handleCommitImportInBackground?(preview, includingDuplicates, expected) ?? false
  }
  @discardableResult package func commitImport(
    _ preview: ImportPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64,
    expectedIdentity: UUID
  ) -> Bool {
    handleCommitImport?(preview, includingDuplicates, expectedRevision, expectedIdentity) ?? false
  }
}
