import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Relai Bitcoin purchases based on RelaiPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let relaiReportHeading = "Transaction history report for "
private let relaiColumns =
  "Date (DD.MM.YYYY) Type BTC amount BTC price Fiat amount excl. fee Fee Counterparty"

func isRelaiDocument(_ raw: String) -> Bool {
  raw.contains(relaiReportHeading)
    && raw.components(separatedBy: .newlines).contains { line in
      line.split(whereSeparator: \.isWhitespace).joined(separator: " ") == relaiColumns
    }
}

func parseRelaiPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let source = "Relai AG"
  var result = ImportPreview(source: source)
  do {
    let lines = raw.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    guard let heading = lines.firstIndex(where: { $0.hasPrefix(relaiReportHeading) }),
      let columns = lines[heading...].firstIndex(of: relaiColumns)
    else {
      throw PortfolioIOError.invalid("Relai: Transaktionsbericht oder BTC-Spalten fehlen")
    }

    let number = #"[0-9]{1,3}(?: [0-9]{3})*(?:\.[0-9]+)?"#
    let purchase =
      #"^([0-9]{2}\.[0-9]{2}\.[0-9]{4}) ([0-9]{2}:[0-9]{2}:[0-9]{2}) Buy (\#(number)) (\#(number)) ([A-Z]{3}) (\#(number)) ([A-Z]{3}) -?(\#(number)) ([A-Z]{3}) .+$"#
    var reportCurrency: String?
    for line in lines.dropFirst(columns + 1) {
      try Task.checkCancellation()
      if line.isEmpty || line == relaiColumns || line.hasPrefix(relaiReportHeading)
        || regexFirst(line, #"^Page [0-9]+ of [0-9]+$"#) != nil
      {
        continue
      }
      guard let fields = regexFirst(line, purchase) else {
        throw PortfolioIOError.invalid(
          "Relai: Transaktionszeile ist kein unterstützter Bitcoin-Kauf")
      }
      let currency = fields[7]
      guard ["CHF", "EUR"].contains(currency), fields[5] == currency, fields[9] == currency else {
        throw PortfolioIOError.invalid(
          "Relai: Kurs, Fiatbetrag und Gebühr brauchen dieselbe CHF- oder EUR-Währung")
      }

      guard reportCurrency == nil || reportCurrency == currency else {
        throw PortfolioIOError.invalid("Relai: Bericht enthält mehrere Kontowährungen")
      }
      reportCurrency = currency
      let shares = try importNumber(fields[3], locale: "en", precision: 8)
      let price = try importNumber(fields[4], locale: "en")
      let gross = decimalValue(try importNumber(fields[6], locale: "en", precision: 2))
      let fee = try importNumber(fields[8], locale: "en", precision: 2)
      guard decimalValue(shares) > 0, decimalValue(price) > 0, gross > 0 else {
        throw PortfolioIOError.invalid("Relai: Stückzahl, Kurs und Fiatbetrag müssen positiv sein")
      }
      // Use the printed fiat amount. The statement exchange rate is a rounded reference.
      let security = try resolveRelaiBitcoin(currency: currency, context: context, result: &result)
      let date = try importDate(fields[1] + " " + fields[2])
      try appendImportTransaction(
        &result, context, type: "BUY", date: date,
        amount: decimalString(gross + decimalValue(fee)), currency: currency, shares: shares,
        securityID: security.id,
        units: [TransactionUnit(type: "FEE", amount: fee, currency: currency)])
    }

    guard !result.transactions.isEmpty else {
      throw PortfolioIOError.invalid("Relai: kein Bitcoin-Kauf im Transaktionsbericht gefunden")
    }
    return result
  } catch {
    var failed = ImportPreview(source: source)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private func resolveRelaiBitcoin(
  currency: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let securities = context.existingSecurities + result.securities
  let matching = securities.filter {
    $0.ticker?.caseInsensitiveCompare("BTC") == .orderedSame
      || ($0.ticker == nil && $0.name == "Bitcoin")
  }
  let eligible = matching.filter { $0.currency == currency && $0.isin == nil && $0.wkn == nil }
  let active = eligible.filter { $0.retired != true }
  let candidates = active.isEmpty ? eligible : active
  guard candidates.count <= 1, matching.isEmpty || !candidates.isEmpty else {
    throw PortfolioIOError.invalid(
      "Relai: Bitcoin-Kennung oder Wertpapierwährung ist widersprüchlich")
  }
  if let existing = candidates.first { return existing }

  let bitcoin = Security(
    id: UUID().uuidString.lowercased(), name: "Bitcoin", currency: currency, ticker: "BTC",
    feed: "COINGECKO", feedProperties: ["COINGECKOCOINID": "bitcoin"])
  result.securities.append(bitcoin)
  return bitcoin
}
