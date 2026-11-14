import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import PortfolioIO
import UniformTypeIdentifiers

package enum ImportKind: String, CaseIterable, Identifiable, Sendable {
  case csv = "CSV-Buchungen"
  case xtb = "XTB Cash Operations (CSV)"
  case tradeRepublic = "Trade Republic (CSV)"
  case pdf = "Wertpapierabrechnungen (PDF)"
  case flex = "Interactive Brokers Flex XML"
  package var id: Self { self }
  package var title: String { L10n.legacyText(rawValue) }
  package var formats: [UTType] {
    switch self {
    case .csv, .xtb, .tradeRepublic: [.commaSeparatedText, .tabSeparatedText]
    case .pdf: [.pdf]
    case .flex: [.xml]
    }
  }
  package var detail: String {
    switch self {
    case .csv:
      L10n.text(
        "CSV with column headers for date, type and amount. You can map other column names."
      )
    case .tradeRepublic:
      L10n.text("Trade Republic transaction export with date, category, type, amount and currency.")
    case .xtb:
      L10n.text(
        "XTB Cash Operations export. The filename starts with the account currency, for example EUR_Konto.csv."
      )
    case .flex: L10n.text("Export from a Flex Query with trades and cash transactions.")
    case .pdf:
      L10n.text(
        "Trade Republic support covers verified purchases, sales, savings plans, dividends, interest and advance lump-sum taxes. Other supported institutions include Baader Bank, Scalable Capital, ING, DKB, comdirect, Consorsbank, S Broker/Sparkasse, Commerzbank, Postbank, Flatex / FinTech Group Bank, N26, Deutsche Bank, DAB, Onvista, DEGIRO, C24, Alpac Capital, Bank11, Bundesschatz, Raisin Bank, Ford Money, Openbank, Tradegate, VW Bank, Upvest and Robinhood. Support covers verified statement variants. Review shares, fees, taxes and foreign currencies in the transaction details before importing."
      )
    }
  }
}

package struct BookingPreview: Identifiable {
  package let id = UUID()
  package let source: ImportPreview
  package let document: DocumentStamp
  package let duplicates: Set<String>

  package init(source: ImportPreview, document: DocumentStamp, duplicates: Set<String>) {
    self.source = source
    self.document = document
    self.duplicates = duplicates
  }
}

package struct BookingImportOptions: Equatable {
  package var kind: ImportKind
  package var account: String
  package var portfolio: String
  package var currencyAccounts: [String: String] = [:]
  package var csvTransferMode: BookingCSVTransferMode = .none
  package var csvNamedDestinations = false
  package var flexCashDestinations: [String: [String: String]] = [:]
  package var flexPortfolioDestinations: [String: String] = [:]
  package var secondaryAccount = ""
  package var pdfTransferAccount = ""
  package var secondaryPortfolio = ""
  package var columns: [String: String] = [:]
  package var delimiter = ""
  package var decimal = ""

  package init(
    kind: ImportKind, account: String, portfolio: String,
    currencyAccounts: [String: String] = [:], csvTransferMode: BookingCSVTransferMode = .none,
    csvNamedDestinations: Bool = false, flexCashDestinations: [String: [String: String]] = [:],
    flexPortfolioDestinations: [String: String] = [:], secondaryAccount: String = "",
    pdfTransferAccount: String = "", secondaryPortfolio: String = "",
    columns: [String: String] = [:], delimiter: String = "", decimal: String = ""
  ) {
    self.kind = kind
    self.account = account
    self.portfolio = portfolio
    self.currencyAccounts = currencyAccounts
    self.csvTransferMode = csvTransferMode
    self.csvNamedDestinations = csvNamedDestinations
    self.flexCashDestinations = flexCashDestinations
    self.flexPortfolioDestinations = flexPortfolioDestinations
    self.secondaryAccount = secondaryAccount
    self.pdfTransferAccount = pdfTransferAccount
    self.secondaryPortfolio = secondaryPortfolio
    self.columns = columns
    self.delimiter = delimiter
    self.decimal = decimal
  }
}
