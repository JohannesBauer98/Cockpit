import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Trade confirmations follow Portfolio Performance 0.90.0's AlpacCapitalPDFExtractor.
import Foundation
import PortfolioCore

private let alpacTradeHeader = "BUY/SELL QTY CURRENCY PRICE GROSSAMOUNT FEES NET AMOUNT Trade Date"
private let alpacDetailHeader =
  "TRADE TIME SETTLE DATE ASSET TYPE STATUS CAPACITY S/U/D CUSIP PRIMARYEXCHANGE NOTE"
private let alpacFeesHeader = "ENTRY TYPE CURRENCY NET AMOUNT DESCRIPTION STATUS"

func isAlpacCapitalDocument(_ text: String) -> Bool {
  text.contains("Alpaca Securities LLC")
}

func parseAlpacCapitalPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let source = "Alpac Capital"
  var result = ImportPreview(source: source)
  do {
    guard isAlpacCapitalDocument(raw) else {
      throw PortfolioIOError.invalid("Alpac Capital: Absender fehlt")
    }
    let lines = raw.components(separatedBy: .newlines).map { line in
      line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty }
    let entries = Array(lines.prefix { $0 != "DISCLOSURES" })
    let inputDate = DateFormatter()
    inputDate.locale = Locale(identifier: "en_US_POSIX")
    inputDate.timeZone = TimeZone(secondsFromGMT: 0)
    inputDate.dateFormat = "MMM dd, yyyy hh:mm:ss a"
    inputDate.isLenient = false
    let outputDate = ISO8601DateFormatter()
    var ticker: String?
    var cusipByTicker: [String: String] = [:]
    var tickerByCUSIP: [String: String] = [:]
    var index = 0
    while index < entries.count {
      let line = entries[index]
      switch line {
      case let order where order.hasPrefix("ORDER ID:"):
        ticker = nil
      case let symbol where symbol.hasPrefix("SYMBOL:"):
        guard let match = regexFirst(symbol, "^SYMBOL: ([A-Z0-9]{1,6}(?:\\.[A-Z]{1,4})?)$") else {
          throw PortfolioIOError.invalid("Alpac Capital: Wertpapiersymbol ist ungültig")
        }
        ticker = match[1]
      case alpacTradeHeader:
        guard let ticker, index + 3 < entries.count, entries[index + 2] == alpacDetailHeader else {
          throw PortfolioIOError.invalid("Alpac Capital: Handelsangaben sind unvollständig")
        }
        let trade = try AlpacTrade(entries[index + 1], details: entries[index + 3])
        guard cusipByTicker[ticker, default: trade.cusip] == trade.cusip,
          tickerByCUSIP[trade.cusip, default: ticker] == ticker
        else {
          throw PortfolioIOError.invalid(
            "Alpac Capital: Wertpapiersymbol und CUSIP widersprechen sich")
        }
        cusipByTicker[ticker] = trade.cusip
        tickerByCUSIP[trade.cusip] = ticker
        let date = try trade.date(input: inputDate, output: outputDate)
        let security = try resolveAlpacSecurity(
          ticker: ticker, cusip: trade.cusip, context: context, result: &result)
        try appendImportTransaction(
          &result, context, type: trade.type, date: date, amount: trade.amount,
          currency: "USD", shares: trade.shares, securityID: security.id, units: trade.units)
        index += 3
      case alpacFeesHeader:
        guard index + 1 < entries.count, entries[index + 1] == "No Fees found." else {
          throw PortfolioIOError.invalid(
            "Alpac Capital: separate Gebühren werden noch nicht unterstützt")
        }
        index += 1
      case let invalid
      where invalid.hasPrefix("BUY/SELL") || invalid.hasPrefix("buy ")
        || invalid.hasPrefix("sell ") || invalid == alpacDetailHeader:
        throw PortfolioIOError.invalid(
          "Alpac Capital: Handelszeile ohne gültige Tabellenüberschrift")
      default:
        break
      }
      index += 1
    }
    guard !result.transactions.isEmpty else {
      throw PortfolioIOError.invalid("Alpac Capital: kein unterstützter USD-Handel gefunden")
    }
    return result
  } catch {
    var failed = ImportPreview(source: source)
    failed.errors.append(error.localizedDescription)
    return failed
  }
}

private struct AlpacTrade {
  let type: String
  let amount: String
  let shares: String
  let units: [TransactionUnit]
  let cusip: String
  let tradeDay: String
  let settlementDay: String
  let time: String

  init(_ row: String, details: String) throws {
    let number = "[0-9.,]+"
    let date = "[A-Z][a-z]{2} [0-9]{2}, [0-9]{4}"
    let pattern =
      "^(buy|sell) (-?\(number)) USD (\(number)) (-?\(number))"
      + "(?: commission: -(\(number)))? (-?\(number)) (\(date))$"
    let detailPattern =
      "^([0-9]{2}:[0-9]{2}:[0-9]{2} (?:AM|PM)) \\(ET\\) (\(date))"
      + " Equity executed (?:agency|principal) ([A-Z0-9]{9})(?: .*)?$"
    guard let trade = regexFirst(row, pattern), let detail = regexFirst(details, detailPattern)
    else { throw PortfolioIOError.invalid("Alpac Capital: unbekannte USD-Handelsausführung") }

    let buy = trade[1] == "buy"
    let quantity = decimalValue(try importNumber(trade[2], locale: "en", precision: 12))
    let price = decimalValue(try importNumber(trade[3], locale: "en", precision: 12))
    let gross = decimalValue(try importNumber(trade[4], locale: "en", precision: 2))
    let net = decimalValue(try importNumber(trade[6], locale: "en", precision: 2))
    let fee = try trade[5].isEmpty ? "0" : importNumber(trade[5], locale: "en", precision: 2)
    guard price > 0, abs(quantity) > 0, abs(quantity) <= 1_000_000,
      buy ? quantity > 0 && gross < 0 && net < 0 : gross > 0 && net > 0,
      net == gross - decimalValue(fee), abs(gross) == rounded(abs(quantity) * price)
    else {
      throw PortfolioIOError.invalid(
        "Alpac Capital: Stückzahl, Kurs, Brutto oder Netto widersprechen sich")
    }

    // PP removes the sign before applying Math.round to the share count scaled to eight decimal places.
    let scaledShares = NSDecimalNumber(decimal: abs(quantity)).doubleValue * 100_000_000
    let whole = scaledShares.rounded(.down)
    let roundedShares = Int64(whole) + (scaledShares - whole >= 0.5 ? 1 : 0)
    guard roundedShares > 0 else {
      throw PortfolioIOError.invalid("Alpac Capital: Stückzahl liegt unter der PP-Auflösung")
    }
    type = buy ? "BUY" : "SELL"
    amount = decimalString(abs(net))
    shares = decimalString(Decimal(roundedShares) / 100_000_000)
    units = fee == "0" ? [] : [TransactionUnit(type: "FEE", amount: fee, currency: "USD")]
    cusip = detail[3]
    tradeDay = trade[7]
    settlementDay = detail[2]
    time = detail[1]
  }

  func date(input: DateFormatter, output: ISO8601DateFormatter) throws -> String {
    let tradeStamp = tradeDay + " " + time
    let settlementStamp = settlementDay + " " + time
    guard let date = input.date(from: tradeStamp), input.string(from: date) == tradeStamp,
      let settlement = input.date(from: settlementStamp),
      input.string(from: settlement) == settlementStamp, settlement >= date
    else {
      throw PortfolioIOError.invalid("Alpac Capital: Handels- oder Valutadatum ist ungültig")
    }
    // The original parser preserves the printed New York time without timezone conversion.
    return String(output.string(from: date).dropLast())
  }
}

private func resolveAlpacSecurity(
  ticker: String, cusip: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let candidates = (context.existingSecurities + result.securities).filter {
    $0.wkn == cusip || $0.ticker == ticker
  }
  guard candidates.count <= 1 else {
    throw PortfolioIOError.invalid("Alpac Capital: CUSIP oder Wertpapiersymbol ist mehrdeutig")
  }
  if let existing = candidates.first {
    guard existing.currency == "USD",
      existing.wkn == nil || existing.wkn == cusip,
      existing.ticker == nil || existing.ticker == ticker
    else {
      throw PortfolioIOError.invalid(
        "Alpac Capital: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return existing
  }
  // Here, PP puts a nine-character CUSIP in the WKN field and omits the name.
  let security = Security(
    id: UUID().uuidString.lowercased(), name: ticker, currency: "USD", wkn: cusip, ticker: ticker,
    feed: "MANUAL")
  result.securities.append(security)
  return security
}
