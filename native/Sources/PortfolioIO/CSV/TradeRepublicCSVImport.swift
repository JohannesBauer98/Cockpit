import PDFAdapters
import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Transaction rules based on TradeRepublicCSVExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

public func parseTradeRepublicCSV(
  _ data: Data, filename: String, context: ImportContext
) -> ImportPreview {
  var result = ImportPreview(source: "Trade Republic (CSV)")
  do {
    guard data.count <= 10_000_000, let text = String(data: data, encoding: .utf8) else {
      throw PortfolioIOError.invalid(
        "Trade Republic: CSV-Datei muss UTF-8 sein und darf 10 MB nicht überschreiten")
    }
    let table = try tradeRepublicCSVTable(text)
    let columns = Dictionary(
      uniqueKeysWithValues: table[0].enumerated().map { ($0.element, $0.offset) })
    guard table.count > 1 else {
      throw PortfolioIOError.invalid("Trade Republic: CSV enthält keine Buchungen")
    }
    guard !context.accountId.isEmpty else {
      throw PortfolioIOError.invalid("Trade Republic: Zielkonto fehlt")
    }

    var dividends: [TradeRepublicCSVDividend] = []
    var transactionIDs: Set<String> = []
    var accountTypes: Set<String> = []
    var currencies: Set<String> = []
    for (index, fields) in table.dropFirst().enumerated() {
      if Task.isCancelled {
        var cancelled = ImportPreview(source: result.source)
        cancelled.errors = ["Trade-Republic-CSV-Import abgebrochen."]
        return cancelled
      }
      let line = index + 2
      let securityCount = result.securities.count
      let transactionCount = result.transactions.count
      let warningCount = result.warnings.count
      do {
        guard fields.count == columns.count else { throw PortfolioIOError.invalid("Falsche Spaltenanzahl") }
        let row = try TradeRepublicCSVRow(fields, columns: columns)
        if !row.transactionID.isEmpty, !transactionIDs.insert(row.transactionID).inserted {
          throw PortfolioIOError.invalid("Doppelte Transaktionskennung")
        }
        if !row.accountType.isEmpty { accountTypes.insert(row.accountType) }
        guard accountTypes.count <= 1 else {
          throw PortfolioIOError.invalid(
            "Die Datei enthält mehrere Kontotypen. Bitte je Konto getrennt importieren.")
        }
        if row.category != "CORPORATE_ACTION" { currencies.insert(row.currency) }
        guard currencies.count <= 1 else {
          throw PortfolioIOError.invalid(
            "Die Datei enthält mehrere Kontowährungen. Bitte je Konto getrennt importieren.")
        }
        if let dividend = try appendTradeRepublicCSVRow(
          row, line: line, filename: filename, context: context, result: &result
        ) {
          dividends.append(dividend)
        }
      } catch {
        result.securities.removeLast(result.securities.count - securityCount)
        result.transactions.removeLast(result.transactions.count - transactionCount)
        result.warnings.removeLast(result.warnings.count - warningCount)
        result.errors.append("Trade-Republic-Zeile \(line): \(error.localizedDescription)")
      }
    }

    reconcileTradeRepublicCSVDividends(dividends, in: &result)
    let usedSecurities = Set(result.transactions.compactMap(\.securityId))
    result.securities.removeAll { !usedSecurities.contains($0.id) }
  } catch {
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func tradeRepublicCSVTable(_ text: String) throws -> [[String]] {
  let required: Set<String> = ["datetime", "category", "type", "amount", "currency"]
  let headerLine = text.split(
    maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: \.isNewline
  ).first.map(String.init) ?? ""
  for delimiter: Character in [",", ";"] {
    guard let header = try? readCSV(headerLine, delimiter: delimiter).first,
      required.isSubset(of: Set(header))
    else { continue }
    guard Set(header).count == header.count else {
      throw PortfolioIOError.invalid("Trade Republic: Doppelte Spaltenüberschrift")
    }
    return try readCSV(text, delimiter: delimiter)
  }
  throw PortfolioIOError.invalid("Trade Republic: Kein unterstützter Transaktionsexport")
}

struct TradeRepublicCSVRow {
  let date: String
  let category: String
  let type: String
  let assetClass: String
  let name: String
  let symbol: String
  let accountType: String
  let transactionID: String
  let currency: String
  let shares: Int64
  let amount: Int64
  let fee: Int64
  let tax: Int64
  let originalAmount: String
  let originalCurrency: String
  let fxRate: String
  let note: String

  init(_ fields: [String], columns: [String: Int]) throws {
    func get(_ key: String) -> String {
      columns[key].map { fields[$0].trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    }
    category = get("category")
    type = get("type")
    assetClass = get("asset_class")
    name = get("name")
    symbol = get("symbol")
    accountType = get("account_type")
    transactionID = get("transaction_id")
    let code = get("currency")
    currency = try tradeRepublicCSVCurrency(code.isEmpty && category == "CORPORATE_ACTION" ? "EUR" : code)
    date = try tradeRepublicCSVDate(get("datetime"))
    shares = abs(try tradeRepublicCSVScaled(get("shares"), factor: 100_000_000))
    amount = try tradeRepublicCSVScaled(get("amount"), factor: 100)
    fee = try tradeRepublicCSVScaled(get("fee"), factor: 100)
    tax = try tradeRepublicCSVScaled(get("tax"), factor: 100)
    originalAmount = get("original_amount")
    originalCurrency = get("original_currency")
    fxRate = get("fx_rate")
    note = get("description")
  }

  var net: Int64 { amount + fee + tax }
  var hasFX: Bool { !originalAmount.isEmpty || !originalCurrency.isEmpty || !fxRate.isEmpty }

  func requireNoFX() throws {
    guard !hasFX else { throw PortfolioIOError.invalid("Dieser Buchungstyp unterstützt keine Fremdwährungsangaben") }
  }

  func security(_ result: inout ImportPreview, _ context: ImportContext) throws -> Security {
    let code = originalCurrency.isEmpty ? currency : try tradeRepublicCSVCurrency(originalCurrency)
    return try importSecurity(
      &result, context, name: name,
      isin: assetClass == "CRYPTO" ? nil : symbol,
      ticker: assetClass == "CRYPTO" ? symbol : nil, currency: code)
  }

  func fx(for security: Security, result: inout ImportPreview) throws -> TradeRepublicCSVFX? {
    if !hasFX, security.currency == currency { return nil }
    guard !originalAmount.isEmpty, !originalCurrency.isEmpty, !fxRate.isEmpty,
      csvFXCurrencies.contains(originalCurrency),
      regexFirst(fxRate, #"^[0-9]+(?:\.[0-9]{1,12})?$"#) != nil,
      let rate = Decimal(string: fxRate, locale: Locale(identifier: "en_US_POSIX")),
      rate > 0, rate <= 1_000_000
    else {
      throw PortfolioIOError.invalid("Vollständige Fremdwährungsdaten in der Wertpapierwährung erforderlich")
    }
    let foreign = try tradeRepublicCSVScaled(originalAmount, factor: 100)
    guard amount != 0, foreign != 0, (amount < 0) == (foreign < 0),
      abs(Decimal(amount) - Decimal(foreign) * rate) <= 1
    else { throw PortfolioIOError.invalid("Fremdwährungsbetrag, Kurs und Bruttobetrag widersprechen sich") }
    if currency == security.currency {
      if originalCurrency == currency {
        guard rate == 1, foreign == amount else {
          throw PortfolioIOError.invalid("Identische Buchungs- und Originalwährung benötigt Kurs 1")
        }
      } else {
        // PP uses the validated amount in the account currency and retains the security currency.
        result.warnings.append(
          "Trade Republic: Der Originalbetrag in \(originalCurrency) wurde nach \(currency) umgerechnet. "
            + "Das Wertpapier wird bereits in \(currency) geführt.")
      }
      return nil
    }
    guard originalCurrency == security.currency else {
      throw PortfolioIOError.invalid("Originalwährung stimmt nicht mit der Wertpapierwährung überein")
    }
    return TradeRepublicCSVFX(
      amount: amount, foreign: foreign, currency: currency, foreignCurrency: originalCurrency,
      rate: rate, scale: fxRate.split(separator: ".").dropFirst().first?.count ?? 0)
  }

  func append(
    _ type: String, amount: Int64, shares: Int64 = 0, security: Security? = nil,
    units: [TransactionUnit] = [], context: ImportContext, result: inout ImportPreview
  ) throws {
    try appendImportTransaction(
      &result, context, type: type, date: date, amount: tradeRepublicCSVDecimal(amount),
      currency: currency, shares: tradeRepublicCSVDecimal(shares, factor: 100_000_000),
      securityID: security?.id, units: units, note: note.isEmpty ? nil : note)
  }

  func charge(_ type: String, value: Int64) -> [TransactionUnit] {
    guard value != 0 else { return [] }
    return [TransactionUnit(type: type, amount: tradeRepublicCSVDecimal(abs(value)), currency: currency)]
  }
}

func tradeRepublicCSVDecimal(_ value: Int64, factor: Int64 = 100) -> String {
  decimalString(Decimal(value) / Decimal(factor))
}

func tradeRepublicCSVScaled(_ input: String, factor: Int64) throws -> Int64 {
  if input.isEmpty { return 0 }
  guard regexFirst(input, #"^[+-]?[0-9]{1,20}(?:\.[0-9]{1,18})?$"#) != nil,
    let number = Double(input)
  else { throw PortfolioIOError.invalid("Ungültige Zahl im Transaktionsexport") }
  let scaled = number * Double(factor)
  // The original parser rounds the scaled Double with Math.round, including negative values.
  guard scaled.isFinite, abs(scaled) <= 9_007_199_254_740_991 else {
    throw PortfolioIOError.invalid("Zahl liegt außerhalb des unterstützten Buchungsbereichs")
  }
  let lower = scaled.rounded(.down)
  return Int64(lower) + (scaled - lower >= 0.5 ? 1 : 0)
}

private func tradeRepublicCSVCurrency(_ code: String) throws -> String {
  guard csvFXCurrencies.contains(code) else {
    throw PortfolioIOError.invalid("Ungültiger Währungscode im Transaktionsexport")
  }
  return code
}

private func tradeRepublicCSVDate(_ input: String) throws -> String {
  guard let timestamp = regexFirst(
    input, #"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,9}))?Z$"#
  ) else { throw PortfolioIOError.invalid("Ungültiger UTC-Zeitstempel im Transaktionsexport") }
  let seconds = try importDate(timestamp[1])
  let fraction = String(timestamp[2].reversed().drop(while: { $0 == "0" }).reversed())
  guard !fraction.isEmpty else { return seconds }
  let digits = ((fraction.count + 2) / 3) * 3
  return seconds + "." + fraction + String(repeating: "0", count: digits - fraction.count)
}
