import AppSession
import AppContracts
import AppInterface
import DesignSystem
import FeatureBookings
import FeatureImports
import FeaturePlanning
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor extension AppModel {
  func connectServices() {
    bookingsStore.model = self
    bookingsStore.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    documentSession.confirmXMLReplacement = { [fileDialogs] imported, url in
      fileDialogs.confirmXMLReplacement(imported, from: url)
    }
    documentSessionDelegate.model = self
    documentSession.model = documentSessionDelegate
    documentSession.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    fileDialogs.model = self
    fileDialogs.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    importStore.model = self
    importStore.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    marketDataCoordinator.model = self
    marketDataCoordinator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
      .store(in: &subscriptions)
    overviewCalculator.model = self
    overviewCalculator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
      .store(in: &subscriptions)
    ppAccountSession.model = self
    ppAccountSession.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    planningStore.model = self
    planningStore.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    reportSettings.model = self
    reportSettings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    selectionChanged = { [weak self] oldValue, selection in
      guard let self else { return }
      if reportScopeSelection != .client && (oldValue == .overview) != (selection == .overview) {
        refresh()
      }
    }
    cancelDocumentOperations = { [overviewCalculator, marketDataCoordinator] in
      overviewCalculator.cancelDocumentWork()
      marketDataCoordinator.cancelDocumentWork()
    }
    readHasPendingImportDrafts = { [documentSession] in !documentSession.pendingImportDrafts.isEmpty
    }
    prepareBackup = { [documentSession] in documentSession.prepareBackup() }
    readDocument = { [documentSession] in documentSession.document }
    writeDocument = { [documentSession] in documentSession.document = $0 }
    readProjectName = { [documentSession] in documentSession.projectName }
    readDocumentIdentity = { [documentSession] in documentSession.documentIdentity }
    readActiveDatabaseURL = { [documentSession] in documentSession.activeDatabaseURL }
    readLinkedFileStatus = { [documentSession] in documentSession.linkedFileStatus }
    readPortfolioWritePhase = { [documentSession] in documentSession.portfolioWritePhase }
    readCanRetryLinkedWrite = { [documentSession] in documentSession.canRetryLinkedWrite }
    handleRetryLinkedWrite = { [documentSession] in documentSession.retryLinkedWrite() }
    readDatabaseReady = { [documentSession] in documentSession.databaseReady }
    readIsOpeningDatabase = { [documentSession] in documentSession.isOpeningDatabase }
    readRecentPortfolios = { [documentSession] in documentSession.recentPortfolios }
    readHistory = { [documentSession] in documentSession.history }
    writeHistory = { [documentSession] in documentSession.history = $0 }
    readRedoAvailable = { [documentSession] in documentSession.redoAvailable }
    writeRedoAvailable = { [documentSession] in documentSession.redoAvailable = $0 }
    readDataDirectory = { [documentSession] in documentSession.dataDirectory }
    readDocumentRevision = { [documentSession] in documentSession.documentRevision }
    readValuationDate = { [reportSettings] in reportSettings.valuationDate }
    writeValuationDate = { [reportSettings] in reportSettings.valuationDate = $0 }
    readCustomStartDate = { [reportSettings] in reportSettings.customStartDate }
    writeCustomStartDate = { [reportSettings] in reportSettings.customStartDate = $0 }
    readPeriod = { [reportSettings] in reportSettings.period }
    writePeriod = { [reportSettings] in reportSettings.period = $0 }
    readReportScopeSelection = { [reportSettings] in reportSettings.reportScopeSelection }
    writeReportScopeSelection = { [reportSettings] in reportSettings.reportScopeSelection = $0 }
    readCostMethod = { [reportSettings] in reportSettings.costMethod }
    writeCostMethod = { [reportSettings] in reportSettings.costMethod = $0 }
    readOptions = { [reportSettings] in reportSettings.options }
    readOverview = { [overviewCalculator] in overviewCalculator.overview }
    writeOverview = { [overviewCalculator] in overviewCalculator.overview = $0 }
    readMarketDataFreshness = { [overviewCalculator] in overviewCalculator.marketDataFreshness }
    writeMarketDataFreshness = { [overviewCalculator] in overviewCalculator.marketDataFreshness = $0
    }
    readBusy = { [overviewCalculator] in overviewCalculator.busy }
    writeBusy = { [overviewCalculator] in overviewCalculator.busy = $0 }
    readMarketDataActivity = { [marketDataCoordinator] in marketDataCoordinator.marketDataActivity }
    writeMarketDataActivity = { [marketDataCoordinator] in
      marketDataCoordinator.marketDataActivity = $0
    }
    readQuoteWarnings = { [marketDataCoordinator] in marketDataCoordinator.quoteWarnings }
    writeQuoteWarnings = { [marketDataCoordinator] in marketDataCoordinator.quoteWarnings = $0 }
    readQuoteUpdating = { [marketDataCoordinator] in marketDataCoordinator.quoteUpdating }
    writeQuoteUpdating = { [marketDataCoordinator] in marketDataCoordinator.quoteUpdating = $0 }
    readQuoteProgress = { [marketDataCoordinator] in marketDataCoordinator.quoteProgress }
    writeQuoteProgress = { [marketDataCoordinator] in marketDataCoordinator.quoteProgress = $0 }
    readQuoteTotal = { [marketDataCoordinator] in marketDataCoordinator.quoteTotal }
    writeQuoteTotal = { [marketDataCoordinator] in marketDataCoordinator.quoteTotal = $0 }
    readConfiguredQuoteProviders = { [marketDataCoordinator] in
      marketDataCoordinator.configuredQuoteProviders
    }
    writeConfiguredQuoteProviders = { [marketDataCoordinator] in
      marketDataCoordinator.configuredQuoteProviders = $0
    }
    readDividendUpdating = { [marketDataCoordinator] in marketDataCoordinator.dividendUpdating }
    writeDividendUpdating = { [marketDataCoordinator] in marketDataCoordinator.dividendUpdating = $0
    }
    readDividendProgress = { [marketDataCoordinator] in marketDataCoordinator.dividendProgress }
    writeDividendProgress = { [marketDataCoordinator] in marketDataCoordinator.dividendProgress = $0
    }
    readDividendTotal = { [marketDataCoordinator] in marketDataCoordinator.dividendTotal }
    writeDividendTotal = { [marketDataCoordinator] in marketDataCoordinator.dividendTotal = $0 }
    readDividendWarnings = { [marketDataCoordinator] in marketDataCoordinator.dividendWarnings }
    writeDividendWarnings = { [marketDataCoordinator] in marketDataCoordinator.dividendWarnings = $0
    }
    readExchangeRatesUpdating = { [marketDataCoordinator] in
      marketDataCoordinator.exchangeRatesUpdating
    }
    writeExchangeRatesUpdating = { [marketDataCoordinator] in
      marketDataCoordinator.exchangeRatesUpdating = $0
    }
    readPpSignedIn = { [ppAccountSession] in ppAccountSession.ppSignedIn }
    writePpSignedIn = { [ppAccountSession] in ppAccountSession.ppSignedIn = $0 }
    readPpSigningIn = { [ppAccountSession] in ppAccountSession.ppSigningIn }
    writePpSigningIn = { [ppAccountSession] in ppAccountSession.ppSigningIn = $0 }
    readPortfolioWindow = { [fileDialogs] in fileDialogs.portfolioWindow }
    writePortfolioWindow = { [fileDialogs] in fileDialogs.portfolioWindow = $0 }
    handlePreparedReport = { [overviewCalculator] override in
      try overviewCalculator.preparedReport(options: override)
    }
    handleStartPlanClock = { [planningStore] in planningStore.startPlanClock() }
    handleStopPlanClock = { [planningStore] in planningStore.stopPlanClock() }
    handleSetPendingImportDraft = { [documentSession] pending, source, identity in
      documentSession.setPendingImportDraft(pending, source: source, for: identity)
    }
    handleConfirmLeavingDatabase = { [documentSession, fileDialogs] in
      documentSession.requireLinkedWriteFinished() && fileDialogs.confirmLeavingDatabase()
    }
    handleCloseDatabase = { [documentSession] in documentSession.closeDatabase() }
    handleEndDatabaseSession = { [documentSession] in documentSession.endDatabaseSession() }
    handleRemoveRecentPortfolio = { [documentSession] entry in
      documentSession.removeRecentPortfolio(entry)
    }
    handleOpenDatabase = { [documentSession] url, entry in
      await documentSession.openDatabase(url, replacing: entry)
    }
    handleChooseOpenDatabase = { [fileDialogs] in fileDialogs.chooseOpenDatabase() }
    handleChooseReplacementDatabase = { [fileDialogs] entry in
      fileDialogs.chooseOpenDatabase(replacing: entry)
    }
    handleChooseNewDatabase = { [fileDialogs] in fileDialogs.chooseNewDatabase() }
    handleCreateDatabase = { [documentSession] url in await documentSession.createDatabase(url) }
    handleReload = { [documentSession] in documentSession.reload() }
    handleRefresh = { [overviewCalculator] in overviewCalculator.refresh() }
    handleSaveDocument = { [documentSession] updated, description, statusMessage in
      documentSession.saveDocument(updated, description: description, statusMessage: statusMessage)
    }
    handleSaveDocumentInBackground = { [documentSession] updated, description, statusMessage, expected in
      await documentSession.saveDocumentInBackground(updated, description: description,
        statusMessage: statusMessage, expected: expected)
    }
    handleUpdateDocument = { [documentSession] description, statusMessage, edit in
      documentSession.updateDocument(description, statusMessage: statusMessage, edit)
    }
    handleSaveTransaction = {
      [bookingsStore] transaction, peerAccountId, targetOwnerId, targetAmount in
      bookingsStore.saveTransaction(
        transaction, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
        targetAmount: targetAmount)
    }
    handleDeleteTransaction = { [bookingsStore] id in bookingsStore.deleteTransaction(id) }
    handleSaveTransactionInBackground = { [bookingsStore] transaction, peer, owner, amount in
      await bookingsStore.saveTransactionInBackground(transaction, peerAccountId: peer,
        targetOwnerId: owner, targetAmount: amount)
    }
    handleDeleteTransactionInBackground = { [bookingsStore] id in
      await bookingsStore.deleteTransactionInBackground(id)
    }
    handleDeleteTransactionsInBackground = { [bookingsStore] ids, expected in
      await bookingsStore.deleteTransactionsInBackground(ids, expected: expected)
    }
    handleCommitDeliveryReversal = { [documentSession] preview, expected in
      documentSession.commitDeliveryReversal(preview, expected: expected)
    }
    handleDeleteTransactions = { [bookingsStore] ids, expectedIdentity, expectedRevision in
      bookingsStore.deleteTransactions(
        ids, expectedIdentity: expectedIdentity, expectedRevision: expectedRevision)
    }
    handleUndo = { [documentSession] in documentSession.undo() }
    handleRedo = { [documentSession] in documentSession.redo() }
    handleMoveHistoryInBackground = { [documentSession] redo in await documentSession.moveHistoryInBackground(redo: redo) }
    handleRequireCurrentDocument = { [documentSession] stamp in
      documentSession.requireCurrentDocument(stamp)
    }
    handleCommitReplacement = { [documentSession] replacement, name, description, expected in
      documentSession.commitReplacement(
        replacement, name: name, description: description, expected: expected)
    }
    handleCommitReplacementInBackground = { [documentSession] replacement, name, description, expected in
      await documentSession.commitReplacementInBackground(
        replacement, name: name, description: description, expected: expected)
    }
    handleImportXML = { [documentSession] url in documentSession.importXML(url) }
    handleImportXMLInBackground = { [documentSession] url, expected in
      await documentSession.importXMLInBackground(url, expected: expected)
    }
    handleExportXML = { [documentSession] url in documentSession.exportXML(url) }
    handleChooseImport = { [fileDialogs] in fileDialogs.chooseImport() }
    handleChooseExport = { [fileDialogs] in fileDialogs.chooseExport() }
    handleChooseBackup = { [fileDialogs] in fileDialogs.chooseBackup() }
    handleChooseRestore = { [fileDialogs] in fileDialogs.chooseRestore() }
    handleChooseRestoreForDocument = { [fileDialogs] stamp in
      fileDialogs.chooseRestore(expected: stamp)
    }
    handleUpdateExchangeRates = { [marketDataCoordinator] in
      marketDataCoordinator.updateExchangeRates()
    }
    handleUpdateSecurityQuotes = { [marketDataCoordinator] securityId, mode in
      marketDataCoordinator.updateQuotes(securityId: securityId, mode: mode)
    }
    handleUpdateSelectionQuotes = { [marketDataCoordinator] securityIds, mode in
      marketDataCoordinator.updateQuotes(securityIds: securityIds, mode: mode)
    }
    handleUpdateAllQuotes = { [marketDataCoordinator] in marketDataCoordinator.updateAllQuotes() }
    handleUpdateAllQuotesWithMode = { [marketDataCoordinator] mode in
      marketDataCoordinator.updateAllQuotes(mode: mode)
    }
    handleCancelQuoteUpdate = { [marketDataCoordinator] in marketDataCoordinator.cancelQuoteUpdate()
    }
    handleSaveMarketDataActivity = { [marketDataCoordinator] in
      marketDataCoordinator.saveMarketDataActivity()
    }
    handleCancelDividendUpdate = { [marketDataCoordinator] in
      marketDataCoordinator.cancelDividendUpdate()
    }
    handleUpdateDividends = { [marketDataCoordinator] securityIds in
      marketDataCoordinator.updateDividends(securityIds: securityIds)
    }
    handleSignInToPP = { [ppAccountSession] in ppAccountSession.signInToPP() }
    handleSaveQuoteAPIKey = { [marketDataCoordinator] key, provider in
      marketDataCoordinator.saveQuoteAPIKey(key, provider: provider)
    }
    handleCancelPPSignIn = { [ppAccountSession] in ppAccountSession.cancelPPSignIn() }
    handleSignOutOfPP = { [ppAccountSession] in ppAccountSession.signOutOfPP() }
    handleRunDuePlans = { [planningStore] in Task { await planningStore.runDuePlans() } }
    handleDuplicateImportIds = { [importStore] preview in importStore.duplicateImportIds(preview) }
    handleCommitSecurityCSVInBackground = { [importStore] preview, expected in
      await importStore.commitSecurityCSVInBackground(preview, expected: expected)
    }
    handleCommitPositionCSVInBackground = { [importStore] preview, duplicates, expected in
      await importStore.commitPositionCSVInBackground(preview, includingDuplicates: duplicates, expected: expected)
    }
    handleCommitImportInBackground = { [importStore] preview, duplicates, expected in
      await importStore.commitImportInBackground(preview, includingDuplicates: duplicates, expected: expected)
    }
    handleCommitSecurityCSV = { [importStore] preview, expectedRevision, expectedIdentity in
      importStore.commitSecurityCSV(
        preview, expectedRevision: expectedRevision, expectedIdentity: expectedIdentity)
    }
    handleCommitPositionCSV = {
      [importStore] preview, includingDuplicates, expectedRevision, expectedIdentity in
      importStore.commitPositionCSV(
        preview, includingDuplicates: includingDuplicates, expectedRevision: expectedRevision,
        expectedIdentity: expectedIdentity)
    }
    handleCommitImport = {
      [importStore] preview, includingDuplicates, expectedRevision, expectedIdentity in
      importStore.commitImport(
        preview, includingDuplicates: includingDuplicates, expectedRevision: expectedRevision,
        expectedIdentity: expectedIdentity)
    }
  }
}
