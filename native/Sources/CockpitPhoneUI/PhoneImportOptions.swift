import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import PortfolioIO

struct PhoneImportOptions: Sendable {
  var account = ""
  var portfolio = ""
  var security = ""
  var delimiter = ""
  var decimal = ""
  var columns: [String: String] = [:]
  var namedDestinations = false
  var transferMode = BookingCSVTransferMode.none
  var secondaryAccount = ""
  var secondaryPortfolio = ""
  var currencyAccounts: [String: String] = [:]
  var pdfCounterpart = ""

  var fields: [String: String] { columns.mapValues(WorkbenchFormat.trimmed).filter { !$0.value.isEmpty } }
  var preset: BookingCSVColumnPreset {
    .init(columns: fields, delimiter: delimiter, decimal: decimal)
  }

  func context(for kind: PhoneImportKind, in document: PortfolioDocument) throws -> ImportContext {
    if !kind.usesDestinations || (kind == .csv && namedDestinations) {
      return .init(accountId: "", baseCurrency: document.baseCurrency, existingSecurities: document.securities)
    }
    return try targets.context(in: document,
      currencyAccounts: kind == .pdf || kind == .flex ? currencyAccounts : [:],
      pdfTransferAccountId: kind == .pdf && !pdfCounterpart.isEmpty ? pdfCounterpart : nil,
      allowPortfolioOnly: kind == .csv)
  }

  func csvMapping(in document: PortfolioDocument) throws -> CSVMapping {
    let named = namedDestinations ? CSVNamedTargets(accounts: document.accounts, portfolios: document.portfolios) : nil
    let transfer = namedDestinations ? nil : try targets.csvTransfers(
      in: document, mode: transferMode, secondaryAccountId: secondaryAccount, secondaryPortfolioId: secondaryPortfolio)
    return CSVMapping(columns: fields, delimiter: delimiter.first, decimalSeparator: decimal.first,
      transferTargets: transfer,
      accountTarget: namedDestinations ? nil : document.accounts.first { $0.id == account },
      portfolioTarget: namedDestinations ? nil : document.portfolios.first { $0.id == portfolio },
      namedTargets: named)
  }

  private var targets: BookingImportTargets {
    .init(accountId: account.isEmpty ? nil : account, portfolioId: portfolio.isEmpty ? nil : portfolio)
  }
}

struct PhoneFlexDraft: Identifiable, Sendable {
  let id = UUID()
  let stamp: DocumentStamp
  let filename: String
  let text: String
  let sources: [IBFlexSourceAccount]

  init(url: URL, stamp: DocumentStamp) throws {
    self.stamp = stamp
    filename = url.lastPathComponent
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    text = try PhoneImportReview.readText(from: url)
    sources = try inspectIBFlexSourceAccounts(text)
  }

  func review(options: PhoneImportOptions, mapping: [String: PhoneFlexTarget],
              in document: PortfolioDocument) throws -> PhoneImportReview {
    let context: ImportContext
    if sources.isEmpty {
      context = try options.context(for: .flex, in: document)
    } else {
      context = .init(accountId: "", baseCurrency: document.baseCurrency, existingSecurities: document.securities)
    }
    let destinations = Dictionary(uniqueKeysWithValues: sources.map { source in
      let picked = mapping[source.id] ?? PhoneFlexTarget()
      let accounts = source.currencies.compactMap { code in
        document.accounts.first { $0.id == picked.accounts[code] }.map { (code, $0) }
      }
      return (source.id, IBFlexStatementDestination(accounts: Dictionary(uniqueKeysWithValues: accounts),
        portfolio: document.portfolios.first { $0.id == picked.portfolio }))
    })
    return .init(expected: stamp, filename: filename,
      source: .single(parseIBFlexXML(text, context: context, statementDestinations: destinations)))
  }
}

struct PhoneFlexTarget: Sendable {
  var accounts: [String: String] = [:]
  var portfolio = ""
}
