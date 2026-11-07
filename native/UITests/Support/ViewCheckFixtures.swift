@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

let searchSecurity = Security(
  id: "sec", name: "Äpfel SE", currency: "USD", isin: "US1234567890", ticker: "APPL")
let euroAccount = Account(id: "eur", name: "Abrechnung", currency: "EUR")
let dollarAccount = Account(id: "usd", name: "Dollarreserve", currency: "USD")
let firstPortfolio = Portfolio(id: "p1", name: "Langfristig", referenceAccountId: euroAccount.id)
let secondPortfolio = Portfolio(id: "p2", name: "Reise", referenceAccountId: dollarAccount.id)
let cashTrade = PortfolioCore.Transaction(
  id: "cashBuy", ownerType: "account", ownerId: dollarAccount.id, type: "BUY",
  date: "2025-01-02T09:15", amount: "100", currency: "USD", shares: "0", securityId: "sec",
  note: "Teilposition für Reise", crossEntryId: "pair")
let portfolioTrade = PortfolioCore.Transaction(
  id: "portfolioBuy", ownerType: "portfolio", ownerId: secondPortfolio.id, type: "BUY",
  date: cashTrade.date, amount: "100", currency: "USD", shares: "1", securityId: "sec",
  note: cashTrade.note, crossEntryId: "pair")
let lookupDocument = PortfolioDocument(
  securities: [searchSecurity], accounts: [euroAccount, dollarAccount],
  portfolios: [firstPortfolio, secondPortfolio], transactions: [cashTrade, portfolioTrade])
let raw = """
  <client><settings><configurationSets>
  <entry><string>PerformanceChartView-PICKER</string><config-set><configurations>
  <config><uuid>default</uuid><name>Standard</name><data>Client-totals</data></config>
  <config><uuid>custom</uuid><name>Vergleich</name><data>Client-totals;#337755;SOLID;false;2;true;#337755,[b]Securityb;#994422;DASH;false;2;true;#994422</data></config>
  </configurations></config-set></entry>
  <entry><string>StatementOfAssetsHistoryView-PICKER</string><config-set><configurations>
  <config><uuid>asset-default</uuid><name>Verlauf und Zuflüsse</name><data>Client-totals,Client-transferals</data></config>
  <config><uuid>asset-custom</uuid><name>Nur Vermögen</name><data>Client-totals</data></config>
  </configurations></config-set></entry>
  </configurationSets></settings></client>
  """
let chartSettings = try! parsePortfolioXML(raw.replacingOccurrences(
  of: "<client>", with: "<client><version>70</version><baseCurrency>EUR</baseCurrency>"))
let security = Security(
  id: "b", name: "Benchmark", currency: "EUR",
  prices: [
    Price(date: "2025-01-01", value: "100"), Price(date: "2025-01-03", value: "120"),
  ])
let account = Account(id: "a", name: "Verrechnung", currency: "EUR")
let portfolio = Portfolio(id: "p", name: "Depot", referenceAccountId: "a")
let deposit = Transaction(
  id: "t", ownerType: "account", ownerId: "a", type: "DEPOSIT",
  date: "2025-01-02", amount: "1000", currency: "EUR", shares: "0")
let document = PortfolioDocument(
  securities: [security], accounts: [account], portfolios: [portfolio],
  transactions: [deposit], rawXml: raw,
  exchangeRates: [
    ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.2")
  ], chartProfiles: chartSettings.chartProfiles)
let interval = DashboardInterval(start: "2025-01-01", end: "2025-01-03")
