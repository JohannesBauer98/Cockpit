import AnalysisState
import AppSession
import AppContracts
import AppInterface
import DesktopComponents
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
    marketDataCoordinator.model = documentSession
    marketDataCoordinator.persistActivity = { [documentSession] activity in
      guard let url = documentSession.activeDatabaseURL else { return }
      try? activity.save(database: url, directory: documentSession.dataDirectory)
    }
    marketDataCoordinator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
      .store(in: &subscriptions)
    overviewCalculator.didFail = { [weak self] in self?.error = $0 }
    overviewCalculator.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
      .store(in: &subscriptions)
    ppAccountSession.model = self
    ppAccountSession.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    planningStore.model = self
    planningStore.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(
      in: &subscriptions)
    reportSettings.didChange = { [weak self] in self?.refresh() }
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
    handlePreparedReport = { [documentSession, reportSettings] override in
      try reportSettings.reportScopeSelection.prepare(in: documentSession.document,
        options: override ?? reportSettings.options)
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
    handleCreateDatabase = { [documentSession] url in documentSession.createDatabase(url) }
    handleReload = { [documentSession] in documentSession.reload() }
    handleRefresh = { [weak self] in
      guard let self, databaseReady else { return }
      let expected = DocumentStamp(documentSession)
      overviewCalculator.refresh(document: document, options: options,
        scope: selection == .overview ? .client : reportScopeSelection, today: ReportDate.day(Date()),
        isCurrent: { [weak self] in
          guard let self else { return false }
          return databaseReady && DocumentStamp(documentSession) == expected
        })
    }
    handleSaveDocument = { [documentSession] updated, description, statusMessage in
      documentSession.saveDocument(updated, description: description, statusMessage: statusMessage)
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
    handleCommitDeliveryReversal = { [documentSession] preview, expected in
      documentSession.commitDeliveryReversal(preview, expected: expected)
    }
    handleDeleteTransactions = { [bookingsStore] ids, expectedIdentity, expectedRevision in
      bookingsStore.deleteTransactions(
        ids, expectedIdentity: expectedIdentity, expectedRevision: expectedRevision)
    }
    handleUndo = { [documentSession] in documentSession.undo() }
    handleRedo = { [documentSession] in documentSession.redo() }
    handleRequireCurrentDocument = { [documentSession] stamp in
      documentSession.requireCurrentDocument(stamp)
    }
    handleCommitReplacement = { [documentSession] replacement, name, description, expected in
      documentSession.commitReplacement(
        replacement, name: name, description: description, expected: expected)
    }
    handleImportXML = { [documentSession] url in documentSession.importXML(url) }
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
    handleRunDuePlans = { [planningStore] in planningStore.runDuePlans() }
    handleDuplicateImportIds = { [importStore] preview in importStore.duplicateImportIds(preview) }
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
