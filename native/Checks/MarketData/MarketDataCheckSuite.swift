func runMarketDataCheckSuite() async throws -> Int {
  return try runMarketDataChecks() + runExchangeQuoteChecks() + runAMFIQuoteChecks()
    + (try await runSecuritySearchChecks()) + (try await runCSSiftingQuoteChecks())
    + (try await runQuoteCacheLeewayChecks()) + (try await runFinnhubQuandlChecks())
    + (try await runDividendProviderChecks()) + (try await runAdditionalSearchChecks())
    + (try await runYahooSearchChecks()) + (try await runJSONArraySelectorChecks())
    + (try await runHTMLQuoteChecks()) + (try runVariableQuoteURLChecks())
    + (try await runGenericQuoteDownloadChecks()) + (try runJSONFilterChecks())
    + (try await runJSONFilterCancellationChecks()) + (try runJSONValueChecks())
    + (try runProviderSeparationChecks()) + (try runJSONUnicodeChecks())
}
