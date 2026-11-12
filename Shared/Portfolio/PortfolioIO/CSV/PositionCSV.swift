import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Bounded position-list CSV import based on PP 0.90.0 CSVPortfolioExtractor.
import Foundation
import PortfolioCore

public struct PositionCSVMapping: Sendable {
  public var columns: [String: String]
  public var delimiter: Character?
  public var decimalSeparator: Character?
  /// Local calendar day for undated purchases and prices.
  public var today: String?

  public init(
    columns: [String: String] = [:], delimiter: Character? = nil,
    decimalSeparator: Character? = nil, today: String? = nil
  ) {
    self.columns = columns
    self.delimiter = delimiter
    self.decimalSeparator = decimalSeparator
    self.today = today
  }
}

public struct PositionCSVPreview: Sendable {
  public private(set) var securities: [Security] = []
  public private(set) var securityUpdates: [SecurityCSVUpdate] = []
  public private(set) var transactions: [Transaction] = []
  public private(set) var warnings: [String] = []
  public private(set) var errors: [String] = []
  public private(set) var possibleDuplicatePurchaseIds: Set<String> = []
  fileprivate var account: Account?
  fileprivate var portfolio: Portfolio?
  fileprivate var baseCurrency: String?
  fileprivate var matchedSecurities: [Security] = []
  fileprivate var pricesByPurchaseId: [String: Price] = [:]

  /// Only the selected pairs contribute securities and historical prices.
  public func selection(includingDuplicates: Set<String> = []) -> PositionCSVSelection {
    let purchases = transactions.filter {
      $0.ownerType == "portfolio"
        && (!possibleDuplicatePurchaseIds.contains($0.id) || includingDuplicates.contains($0.id))
    }
    let pairs = Set(purchases.compactMap(\.crossEntryId))
    let securityIds = Set(purchases.compactMap(\.securityId))
    var pricesBySecurity: [String: [String: Price]] = [:]
    for purchase in purchases {
      if let id = purchase.securityId, let price = pricesByPurchaseId[purchase.id] {
        pricesBySecurity[id, default: [:]][price.date] = price
      }
    }
    return PositionCSVSelection(
      securities: securities.filter { securityIds.contains($0.id) }.map { security in
        var selected = security
        selected.prices = (pricesBySecurity[security.id] ?? [:]).values.sorted { $0.date < $1.date }
        return selected
      },
      securityUpdates: securityUpdates.compactMap { change in
        guard let prices = pricesBySecurity[change.before.id] else { return nil }
        var after = change.before
        after.prices = (after.prices.filter { prices[$0.date] == nil } + prices.values)
          .sorted { $0.date < $1.date }
        return after == change.before ? nil : SecurityCSVUpdate(before: change.before, after: after)
      },
      transactions: transactions.filter { $0.crossEntryId.map(pairs.contains) == true })
  }
}

public struct PositionCSVSelection: Sendable {
  public let securities: [Security]
  public let securityUpdates: [SecurityCSVUpdate]
  public let transactions: [Transaction]
}

extension PositionCSVPreview {
  fileprivate init(
    securities: [Security], securityUpdates: [SecurityCSVUpdate], transactions: [Transaction],
    warnings: [String], errors: [String], account: Account, portfolio: Portfolio,
    baseCurrency: String, matchedSecurities: [Security],
    possibleDuplicatePurchaseIds: Set<String>, pricesByPurchaseId: [String: Price]
  ) {
    self.securities = securities
    self.securityUpdates = securityUpdates
    self.transactions = transactions
    self.warnings = warnings
    self.errors = errors
    self.account = account
    self.portfolio = portfolio
    self.baseCurrency = baseCurrency
    self.matchedSecurities = matchedSecurities
    self.possibleDuplicatePurchaseIds = possibleDuplicatePurchaseIds
    self.pricesByPurchaseId = pricesByPurchaseId
  }

  fileprivate init(error: String) { self.errors = [error] }
}

private let positionColumns = [
  "date": "Datum", "time": "Uhrzeit", "isin": "ISIN", "wkn": "WKN",
  "ticker": "Ticker-Symbol", "name": "Wertpapiername", "value": "Wert",
  "currency": "Währung", "shares": "Stück", "note": "Notiz", "quoteDate": "Kursdatum",
  "quote": "Kurs", "account": "Konto", "portfolio": "Depot",
  "gross": "Bruttobetrag", "currencyGross": "Währung Bruttobetrag", "exchangeRate": "Wechselkurs",
]

/// Each accepted row yields a BUY with a paired cash debit and may add a historical quote.
/// A mixed preview shows accepted rows and errors; the entire preview is then blocked.
public func parsePositionCSV(
  _ text: String, document: PortfolioDocument, account: Account, portfolio: Portfolio,
  mapping: PositionCSVMapping = .init()
) -> PositionCSVPreview {
  do {
    guard !account.id.isEmpty, !portfolio.id.isEmpty,
      document.accounts.filter({ $0.id == account.id }) == [account],
      document.portfolios.filter({ $0.id == portfolio.id }) == [portfolio]
    else { throw PortfolioIOError.invalid("Ausgewähltes Konto oder Depot fehlt oder ist mehrdeutig") }
    guard Set(document.securities.map(\.id)).count == document.securities.count,
      !document.securities.contains(where: { $0.id.isEmpty })
    else { throw PortfolioIOError.invalid("Wertpapier-IDs sind doppelt oder fehlen") }

    let first = text.components(separatedBy: .newlines).first ?? ""
    let delimiter = mapping.delimiter ?? (first.contains(";") ? ";" : first.contains("\t") ? "\t" : ",")
    var rows = try readCSV(text, delimiter: delimiter)
    guard rows.count > 1 else { throw PortfolioIOError.invalid("CSV enthält keine Bestandszeilen") }
    let headers = rows.removeFirst().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    guard Set(headers).count == headers.count else {
      throw PortfolioIOError.invalid("Doppelte Spaltenüberschrift")
    }
    guard Set(mapping.columns.keys).isSubset(of: Set(positionColumns.keys)) else {
      throw PortfolioIOError.invalid("CSV-Spaltenzuordnung enthält unbekannte Felder")
    }
    let custom = mapping.columns.filter { !$0.value.isEmpty }
    var fields = positionColumns.merging(custom) { _, new in new }
    let indices = Dictionary(uniqueKeysWithValues: headers.enumerated().map { ($0.element, $0.offset) })
    let aliases = ["date": ["Datum Wert"], "quote": ["Schluss", "Schlusskurs", "Close"],
                   "currencyGross": ["Bruttowährung"]]
    for (key, alternatives) in aliases where custom[key] == nil && fields[key].flatMap({ indices[$0] }) == nil {
      let matches = alternatives.filter { indices[$0] != nil }
      guard matches.count <= 1 else {
        throw PortfolioIOError.invalid("Mehrere CSV-Spalten für „\(positionColumns[key] ?? key)“")
      }
      if let match = matches.first { fields[key] = match }
    }
    let mapped = fields.compactMapValues { indices[$0] }
    guard ["value", "shares"].allSatisfy({ mapped[$0] != nil }),
      ["isin", "wkn", "ticker", "name"].contains(where: { mapped[$0] != nil })
    else { throw PortfolioIOError.invalid("Wert, Stückzahl oder Wertpapierkennung fehlt") }
    let mappedIndices = Set(mapped.values)
    guard mappedIndices.count == mapped.count else {
      throw PortfolioIOError.invalid("Eine CSV-Spalte ist mehrfach zugeordnet")
    }

    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let today = mapping.today ?? formatter.string(from: Date())
    let locale = mapping.decimalSeparator == "," ? "de" : mapping.decimalSeparator == "." ? "en" : "auto"
    let original = Dictionary(uniqueKeysWithValues: document.securities.map { ($0.id, $0) })
    var working = document.securities
    var touched = Set<String>()
    var importedPrices: [String: [String: String]] = [:]
    var pricesByPurchaseId: [String: Price] = [:]
    var transactions: [Transaction] = []
    var errors: [String] = []
    var hasAssumedDate = false
    for (index, row) in rows.enumerated() {
      do {
        guard row.count == headers.count else {
          throw PortfolioIOError.invalid("Falsche Spaltenanzahl")
        }
        let values = row.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func value(_ key: String) -> String { mapped[key].map { values[$0] } ?? "" }
        for column in headers.indices where !mappedIndices.contains(column) && !values[column].isEmpty {
          throw PortfolioIOError.invalid("Gefüllte Spalte „\(headers[column])“ ist nicht zugeordnet")
        }
        guard value("account").isEmpty || value("account") == account.name,
          value("portfolio").isEmpty || value("portfolio") == portfolio.name
        else { throw PortfolioIOError.invalid("CSV-Zielname stimmt nicht mit ausgewähltem Konto oder Depot überein") }
        let currency = value("currency").isEmpty ? document.baseCurrency : value("currency")
        guard csvFXCurrencies.contains(currency), currency == account.currency else {
          throw PortfolioIOError.invalid("Buchungswährung stimmt nicht mit dem ausgewählten Konto überein")
        }
        let amount = try absolute(importNumber(value("value"), locale: locale, precision: 2))
        let shares = try absolute(importNumber(value("shares"), locale: locale, precision: 8))
        guard Int64(try scaledInteger(amount, exponent: 2)) != nil,
          let scaledShares = Int64(try scaledInteger(shares, exponent: 8)), scaledShares > 0
        else { throw PortfolioIOError.invalid("Kaufwert oder Stückzahl liegt außerhalb des gültigen Bereichs") }

        let day = value("date")
        let time = value("time")
        guard time.isEmpty || (!day.isEmpty && regexFirst(time, "^[0-9]{2}:[0-9]{2}$") != nil) else {
          throw PortfolioIOError.invalid("Uhrzeit benötigt ein Buchungsdatum und das Format HH:mm")
        }
        let date = try positionDay(day.isEmpty ? today : day) + (time.isEmpty ? "T00:00:00" : "T" + time + ":00")
        let transactionDate = try importDate(date)
        let price: Price?
        if value("quote").isEmpty {
          guard value("quoteDate").isEmpty else { throw PortfolioIOError.invalid("Kursdatum benötigt einen Kurs") }
          price = nil
        } else {
          let quote = try importNumber(value("quote"), locale: locale, precision: 8)
          guard let scaledQuote = Int64(try scaledInteger(quote, exponent: 8)), scaledQuote >= 0 else {
            throw PortfolioIOError.invalid("Kurs liegt außerhalb des gültigen Bereichs")
          }
          let quoteDay = value("quoteDate")
          price = Price(date: try positionDay(quoteDay.isEmpty ? today : quoteDay), value: quote)
        }

        let isin = value("isin"), ticker = value("ticker"), wkn = value("wkn")
        let key = isin.isEmpty ? (ticker.isEmpty ? wkn : ticker) : isin
        let name = value("name").isEmpty && !key.isEmpty ? "Importiertes Wertpapier: " + key : value("name")
        var candidate = ImportPreview(source: "CSV")
        let context = ImportContext(
          accountId: account.id, portfolioId: portfolio.id, baseCurrency: document.baseCurrency,
          existingSecurities: working, accountCurrency: account.currency)
        let gross = value("gross"), grossCurrency = value("currencyGross"), rate = value("exchangeRate")
        let rateOnly = gross.isEmpty && grossCurrency.isEmpty && !rate.isEmpty
        var conversion = rateOnly ? nil : try csvExplicitFXUnit(
          type: "BUY", currency: currency, amount: amount, units: [], gross: gross,
          grossCurrency: grossCurrency, exchangeRate: rate, locale: locale)
        var security = try importSecurity(
          &candidate, context, name: name, isin: isin, wkn: wkn.isEmpty ? nil : wkn,
          ticker: ticker, currency: conversion?.forexCurrency ?? currency)
        let isNew = !candidate.securities.isEmpty
        if isNew { security.feed = nil }
        if rateOnly {
          conversion = try csvRateOnlyUnit(
            type: "BUY", currency: currency, amount: amount, units: [],
            securityCurrency: security.currency, exchangeRate: rate, locale: locale)
        }
        guard security.currency == (conversion?.forexCurrency ?? currency) else {
          throw PortfolioIOError.invalid("Abweichende Wertpapierwährung benötigt belegte Umrechnung")
        }
        if let price {
          if let prior = importedPrices[security.id]?[price.date], prior != price.value {
            throw PortfolioIOError.invalid("Widersprüchliche Kurse am \(price.date)")
          }
          guard Set(security.prices.map(\.date)).count == security.prices.count else {
            throw PortfolioIOError.invalid("Vorhandene Kursdaten für \(security.name) sind mehrdeutig")
          }
          security.prices.removeAll { $0.date == price.date }
          security.prices.append(price)
          security.prices.sort { $0.date < $1.date }
        }
        try appendImportTransaction(
          &candidate, context, type: "BUY", date: transactionDate, amount: amount,
          currency: currency, shares: shares, securityID: security.id,
          units: conversion.map { [$0] } ?? [],
          note: value("note").isEmpty ? nil : value("note"))
        if let price, let purchase = candidate.transactions.first {
          importedPrices[security.id, default: [:]][price.date] = price.value
          pricesByPurchaseId[purchase.id] = price
        }
        if isNew { working.append(security) }
        else if let target = working.firstIndex(where: { $0.id == security.id }) { working[target] = security }
        touched.insert(security.id)
        transactions += candidate.transactions
        if day.isEmpty { hasAssumedDate = true }
      } catch {
        errors.append("Bestandszeile \(index + 1): \(error.localizedDescription)")
      }
    }
    var warnings: [String] = []
    if !transactions.isEmpty {
      warnings.append("Jeder Kauf belastet das ausgewählte Konto. Bitte Kaufwerte und Stückzahlen prüfen.")
    }
    if hasAssumedDate {
      warnings.append("Zeilen ohne Buchungsdatum verwenden den Importtag. An einem späteren Tag können dieselben Zeilen als neue Käufe erscheinen.")
    }
    return PositionCSVPreview(
      securities: working.filter { original[$0.id] == nil },
      securityUpdates: working.compactMap { security in
        guard let before = original[security.id], before != security else { return nil }
        return SecurityCSVUpdate(before: before, after: security)
      },
      transactions: transactions,
      warnings: warnings,
      errors: errors, account: account, portfolio: portfolio, baseCurrency: document.baseCurrency,
      matchedSecurities: document.securities.filter { touched.contains($0.id) },
      possibleDuplicatePurchaseIds: positionCSVDuplicatePurchaseIds(
        transactions, in: document, account: account, portfolio: portfolio),
      pricesByPurchaseId: pricesByPurchaseId)
  } catch {
    return PositionCSVPreview(error: error.localizedDescription)
  }
}

private func positionDay(_ day: String) throws -> String {
  guard regexFirst(day, "^(?:[0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{2}\\.[0-9]{2}\\.[0-9]{4}|[0-9]{8})$") != nil else {
    throw PortfolioIOError.invalid("Ungültiges Datum: \(day)")
  }
  return String(try importDate(day).prefix(10))
}

/// Materializes selected pairs from a parser-produced preview and preflights the native mutation.
/// The persistence layer must additionally bind the preview to the project and revision.
public func applyPositionCSV(
  _ preview: PositionCSVPreview, to document: PortfolioDocument,
  includingDuplicates: Set<String> = []
) throws -> PortfolioDocument {
  guard preview.errors.isEmpty, !preview.transactions.isEmpty,
    let account = preview.account, let portfolio = preview.portfolio
  else { throw PortfolioIOError.invalid("Bestandsvorschau enthält Fehler oder keine Käufe") }
  guard document.baseCurrency == preview.baseCurrency,
    document.accounts.filter({ $0.id == account.id }) == [account],
    document.portfolios.filter({ $0.id == portfolio.id }) == [portfolio]
  else { throw PortfolioIOError.invalid("Zielkonto, Depot oder Basiswährung wurden geändert") }
  guard includingDuplicates.isSubset(of: preview.possibleDuplicatePurchaseIds),
    preview.possibleDuplicatePurchaseIds == positionCSVDuplicatePurchaseIds(
      preview.transactions, in: document, account: account, portfolio: portfolio)
  else { throw PortfolioIOError.invalid("Die möglichen Dubletten haben sich geändert. Erstelle eine neue Vorschau.") }
  let selected = preview.selection(includingDuplicates: includingDuplicates)
  guard !selected.transactions.isEmpty else {
    throw PortfolioIOError.invalid("Keine Käufe zur Übernahme ausgewählt")
  }

  var updated = document
  let originals = Dictionary(grouping: document.securities, by: \.id)
  for security in preview.matchedSecurities where originals[security.id] != [security] {
    throw PortfolioIOError.invalid("Wertpapier wurde seit der Vorschau geändert: \(security.name)")
  }
  for change in selected.securityUpdates {
    guard let index = updated.securities.firstIndex(where: { $0.id == change.before.id }) else {
      throw PortfolioIOError.invalid("Wertpapier für Kursänderung fehlt")
    }
    updated.securities[index] = change.after
  }
  guard selected.securities.allSatisfy({ originals[$0.id] == nil }) else {
    throw PortfolioIOError.invalid("Doppelte neue Wertpapier-ID")
  }
  updated.securities += selected.securities
  let existingTransactions = Set(document.transactions.map(\.id))
  let existingPairs = Set(document.transactions.compactMap(\.crossEntryId))
  guard selected.transactions.allSatisfy({
    !existingTransactions.contains($0.id) && $0.crossEntryId.map { !existingPairs.contains($0) } == true
  }) else { throw PortfolioIOError.invalid("Kaufbuchungen der Vorschau sind bereits vorhanden") }

  updated.transactions += selected.transactions
  try validatePortfolioXMLMutation(updated)
  return updated
}
