import Foundation

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
}
func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
  guard try condition() else { throw CheckFailure(description: message) }
}

do {
  let requested = ProcessInfo.processInfo.environment["PP_CHECK_MODULES"]
  let modules = Set(
    (requested ?? "core,io,persistence,private,market,authentication").split(separator: ",").map(
      String.init))
  let valid: Set<String> = ["core", "io", "persistence", "private", "market", "authentication"]
  guard !modules.isEmpty, modules.isSubset(of: valid) else {
    throw CheckFailure(
      description:
        "Unbekanntes Prüfmodul. Erlaubt: core,io,persistence,private,market,authentication")
  }
  if requested != nil {
    print("Ausgewählte Prüfmodule: " + modules.sorted().joined(separator: ", "))
  }
  let example = modules.contains("io") || modules.contains("persistence")
    ? try ExamplePortfolioFixture.load() : nil
  let core = modules.contains("core")
    ? try runCoreChecks() + runCrossCurrencyChecks() + runPaymentsBoundaryChecks() : 0
  let io: Int
  if modules.contains("io") {
    let checks: [() throws -> Int] = [
      { try runIOChecks() },
      { try runImportBatchChecks() },
      { try runChartProfileChecks() },
      { try runIBFlexCategoriesChecks() },
      { try runN26Checks() },
      { try runCSVTransferChecks() },
      { try runSecurityCSVChecks() },
      { try runDeutscheBankChecks() },
      { try runTradeRepublicChecks() },
      { try runPositionCSVChecks() },
      { try runPositionCSVDuplicateChecks() },
      { try runTypedGroupWeightChecks() },
      { try runDeliveryReversalChecks() },
      { try runInvestmentHeatmapChecks() },
      { try runDABChecks() },
      { try runOnvistaChecks() },
      { try runDegiroChecks() },
      { try runC24Checks() },
      { try runAlpacCapitalChecks() },
      { try runBank11Checks() },
      { try runBundesschatzChecks() },
      { try runRaisinBankChecks() },
      { try runFordMoneyChecks() },
      { try runOpenBankChecks() },
      { try runTradegateChecks() },
      { try runAdditionalStatementPDFChecks() },
      { try runVolkswagenBankChecks() },
      { try runBawagChecks() },
      { try runOrangeBankChecks() },
      { try runXTBCSVChecks() },
      { try runTradeRepublicCSVChecks() },
      { try runTradeRepublicCorrectionChecks() },
      { try runRelaiChecks() },
      { try runRobinhoodChecks() },
      { try runSuresseDirektBankChecks() },
      { try runNordaxBankChecks() },
      { try runUpvestChecks() },
      { try runDebitumInvestmentsChecks() },
      { try runAudiBankChecks() },
      { try runChaseChecks() },
      { try runBank99Checks() },
      { try runNIBCBankChecks() },
      { try runFidelityInternationalChecks() },
      { try runFreiburgerKantonalbankChecks() },
      { try runVolksbankWienChecks() },
      { try runSimpelChecks() },
      { try runAvivaChecks() },
      { try runWealthsimpleChecks() },
      { try runThurgauerKantonalbankChecks() },
      { try runSchwabChecks() },
      { try runAustrianAnadiBankChecks() },
      { try runHargreavesLansdownChecks() },
      { try runETradeChecks() },
      { try runFirstradeChecks() },
      { try runKFintechChecks() },
      { try runAkfBankChecks() },
      { try runABNAMROChecks() },
      { try runBarclaysBankIrelandChecks() },
      { try runCommSecChecks() },
      { try runBondoraCapitalChecks() },
      { try runDekaBankChecks() },
      { try runDZBankGroupChecks() },
      { try runEbaseChecks() },
      { try runRaiffeisenChecks() },
      { try runEasyBankChecks() },
      { try runSutorBankChecks() },
      { try runPostfinanceChecks() },
      { try runQuirinBankChecks() },
      { try runErsteBankChecks() },
      { try runSwissquoteChecks() },
      { try runTargobankChecks() },
      { try runCryptoStatementPDFChecks() },
      { try runSaxoBankChecks() },
      { try runArkeaDirectBankChecks() },
      { try runDirekt1822BankChecks() },
      { try runAlpianChecks() },
      { try runDADATChecks() },
      { try runFILFondbankChecks() },
      { try runFondsdepotBankChecks() },
      { try runKeytradeBankChecks() },
      { try runKBCGroupChecks() },
      { try runLiechtensteinischeLBChecks() },
      { try runUBSBankChecks() },
      { try runZuercherKantonalbankChecks() },
      { try runCreditSuisseChecks() },
      { try runHypothekarbankLenzburgChecks() },
      { try runBankSLMChecks() },
      { try runTigerBrokersChecks() },
      { try runSantanderConsumerBankChecks() },
      { try runMLPBankingChecks() },
      { try runGenoBrokerChecks() },
      { try runFindependentChecks() },
      { try runMorganStanleyChecks() },
      { try runPictetChecks() },
      { try runStGallerKantonalbankChecks() },
      { try runLGTBankChecks() },
      { try runOldenburgischeLandesbankChecks() },
      { try runUnicreditChecks() },
      { try runQuestradeChecks() },
      { try runTrading212Checks() },
      { try runWirBankChecks() },
      { try runRevolutChecks() },
      { try runLimeTradingChecks() },
      { try runLibertyVorsorgeChecks() },
      { try runWeberbankChecks() },
      { try runMerkurPrivatBankChecks() },
      { try runVDKBankChecks() },
      { try runApoBankChecks() },
      { try runSunriseChecks() },
      { try runScorePriorityChecks() },
      { try runDreiBankenEDVChecks() },
      { try runVanguardGroupEuropeChecks() },
      { try runSchelhammerCapitalBankChecks() },
      { try runCetesDirectoChecks() },
      { try runBourseDirectChecks() },
      { try runUmweltBankChecks() },
      { try runBBVAChecks() },
      { try runBoursoBankChecks() },
      { try runDirectaSimChecks() },
      { try runGladbacherBankChecks() },
      { try runRenaultBankDirektChecks() },
      { try runHelloBankChecks() },
      { try runContractNotePDFChecks() },
      { try runPaymentStatementPDFChecks() },
    ]
    io = try checks.reduce(0) { total, check in total + (try check()) }
      + (example?.checkXMLRoundtrip() ?? 0)
  } else {
    io = 0
  }
  let persistence =
    modules.contains("persistence")
    ? try runPersistenceChecks() + runBatchDeletionChecks() + runExDatePersistenceChecks()
      + (example?.checkPersistence() ?? 0) : 0
  let privateChecks = modules.contains("private") ? try runPrivateCoreChecks() : 0
  let market =
    modules.contains("market")
    ? try runMarketDataChecks() + runExchangeQuoteChecks() + runAMFIQuoteChecks()
      + (try await runSecuritySearchChecks()) + (try await runCSSiftingQuoteChecks())
      + (try await runQuoteCacheLeewayChecks()) + (try await runFinnhubQuandlChecks())
      + (try await runDividendProviderChecks()) + (try await runAdditionalSearchChecks())
      + (try await runYahooSearchChecks()) + (try await runJSONArraySelectorChecks())
      + (try await runHTMLQuoteChecks()) + (try runVariableQuoteURLChecks())
      + (try await runGenericQuoteDownloadChecks()) + (try runJSONFilterChecks())
      + (try await runJSONFilterCancellationChecks()) + (try runJSONValueChecks())
      + (try runProviderSeparationChecks()) + (try runJSONUnicodeChecks()) : 0
  let authentication = modules.contains("authentication") ? try await runAuthenticationChecks() : 0
  print(
    "Native Prüfungen bestanden: \(core + io + persistence + privateChecks + market + authentication) (Kern \(core), XML \(io), Datenbank \(persistence), Kurse \(market), Anmeldung \(authentication), private Referenz \(privateChecks))"
  )
} catch {
  FileHandle.standardError.write(Data("Prüfung fehlgeschlagen: \(error)\n".utf8))
  exit(1)
}
