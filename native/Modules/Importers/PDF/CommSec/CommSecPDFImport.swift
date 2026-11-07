import ImportKit
// SPDX-License-Identifier: EPL-1.0
// AUD trade statements based on CommSecPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let commSecIssuer = "Commonwealth Securities Limited"
private let commSecDate = #"[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}"#
private let commSecNumber = #"[0-9.,]+"#
private let commSecTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#

func isCommSecDocument(_ raw: String) -> Bool {
  regexFirst(raw, #"^[ \t]*Commonwealth Securities Limited\.[ \t]*$"#, options: .anchorsMatchLines)
    != nil
    && regexFirst(raw, #"^[ \t]*WE HAVE (?:BOUGHT|SOLD) "#, options: .anchorsMatchLines) != nil
}

func parseCommSecPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: commSecIssuer)
  do {
    guard isCommSecDocument(raw) else {
      throw PortfolioIOError.invalid("CommSec: Absender oder Handelsbestätigung fehlt")
    }
    let rows = raw.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
    let headings = rows.indices.filter { rows[$0].hasPrefix("WE HAVE ") }
    guard headings.count == 1, let heading = headings.first,
      let direction = regexFirst(
        rows[heading], #"^WE HAVE (BOUGHT|SOLD) THE FOLLOWING SECURITIES FOR YOU(?: Ex Dividend)?$"#
      )
    else {
      throw PortfolioIOError.invalid("CommSec: Handelsrichtung fehlt oder ist mehrdeutig")
    }
    let bought = direction[1] == "BOUGHT"
    let contract = rows[(heading + 1)...]
    func match(_ prefix: String, _ pattern: String) throws -> [String] {
      let candidates = contract.filter { $0.hasPrefix(prefix) }
      guard candidates.count == 1, let line = candidates.first,
        let fields = regexFirst(line, pattern)
      else {
        throw PortfolioIOError.invalid("CommSec: \(prefix) fehlt oder ist mehrdeutig")
      }
      return fields
    }
    let positions = contract.indices.filter { contract[$0].hasPrefix("COMPANY") }
    guard positions.count == 1, let position = positions.first, position + 1 < contract.endIndex,
      let name = regexFirst(contract[position], #"^COMPANY(:)? (.+)$"#)
    else {
      throw PortfolioIOError.invalid("CommSec: eindeutiger Wertpapiername fehlt")
    }
    let tickerPattern =
      name[1].isEmpty
      ? #"^SECURITY ORDINARY FULLY PAID (\#(commSecTicker))$"#
      : #"^(\#(commSecTicker))$"#
    guard let ticker = regexFirst(contract[position + 1], tickerPattern) else {
      throw PortfolioIOError.invalid("CommSec: Wertpapiersymbol fehlt")
    }

    let order = try match("AS AT DATE:", #"^AS AT DATE: (\#(commSecDate)) (.+)$"#)
    let quantity: [String]
    if let printed = regexFirst(order[2], #"^(\#(commSecNumber)) (\#(commSecNumber))$"#) {
      quantity = printed
    } else {
      guard order[2] == "UNITS AT PRICE" else {
        throw PortfolioIOError.invalid("CommSec: Stückzahl und Kurs fehlen")
      }
      quantity = try match(
        "CONFIRMATION NO:", #"^CONFIRMATION NO: \S+ (\#(commSecNumber)) (\#(commSecNumber))$"#)
    }
    let shares = try importNumber(quantity[1], locale: "en", precision: 8)
    let price = try importNumber(quantity[2], locale: "en")
    let totalUnits = try match("TOTAL UNITS:", #"^TOTAL UNITS: (\#(commSecNumber))$"#)
    guard decimalValue(shares) > 0, decimalValue(price) > 0,
      try shares == importNumber(totalUnits[1], locale: "en", precision: 8)
    else {
      throw PortfolioIOError.invalid(
        "CommSec: ausgewiesene Gesamtstückzahl widerspricht dem Handel")
    }
    let date = try commSecDay(order[1])
    let settlement = try match("SETTLEMENT DATE:", #"^SETTLEMENT DATE: (\#(commSecDate))$"#)
    guard try commSecDay(settlement[1]) >= date else {
      throw PortfolioIOError.invalid("CommSec: Valuta liegt vor dem Handelstag")
    }

    let consideration = try match(
      "CONSIDERATION ", #"^CONSIDERATION \(AUD\): \$(\#(commSecNumber))(?: .*)?$"#)
    let brokerage = try match(
      "BROKERAGE & COSTS INCL GST:", #"^BROKERAGE & COSTS INCL GST: \$(\#(commSecNumber)) .+$"#)
    let gst = try match("TOTAL GST:", #"^TOTAL GST: \$(\#(commSecNumber))(?: .*)?$"#)
    let application = try match(
      "APPLICATION MONEY:", #"^APPLICATION MONEY: \$(\#(commSecNumber))$"#)
    let netLabel = bought ? "TOTAL COST:" : "NET PROCEEDS:"
    let netPattern =
      bought ? #"^TOTAL COST: \$(\#(commSecNumber))$"# : #"^NET PROCEEDS: \$(\#(commSecNumber))$"#
    let total = try match(netLabel, netPattern)

    let gross = decimalValue(try importNumber(consideration[1], locale: "en", precision: 2))
    let fee = try importNumber(brokerage[1], locale: "en", precision: 2)
    let tax = try importNumber(gst[1], locale: "en", precision: 2)
    let applicationMoney = try importNumber(application[1], locale: "en", precision: 2)
    let net = try importNumber(total[1], locale: "en", precision: 2)
    guard applicationMoney == "0", gross > 0, decimalValue(net) > 0,
      decimalValue(tax) <= decimalValue(fee),
      decimalValue(net) == gross + (bought ? decimalValue(fee) : -decimalValue(fee))
    else {
      throw PortfolioIOError.invalid(
        "CommSec: Handelswert, Brokerage, GST oder Nettobetrag widersprechen sich")
    }
    let reference = try match("ORDER NO:", #"^ORDER NO: (.+)$"#)
    let security = try importSecurity(
      &result, context, name: name[2], ticker: ticker[1], currency: "AUD")
    guard security.currency == "AUD" else {
      throw PortfolioIOError.invalid("CommSec: vorhandenes Wertpapier hat eine abweichende Währung")
    }
    // PP records the included GST as a tax unit as well as keeping it in the brokerage fee.
    let units = [
      TransactionUnit(type: "TAX", amount: tax, currency: "AUD"),
      TransactionUnit(type: "FEE", amount: fee, currency: "AUD"),
      TransactionUnit(type: "FEE", amount: applicationMoney, currency: "AUD"),
    ]
    try appendImportTransaction(
      &result, context, type: bought ? "BUY" : "SELL", date: date, amount: net, currency: "AUD",
      shares: shares, securityID: security.id, units: units, note: "Order No: " + reference[1])
    if decimalValue(tax) > 0 {
      result.warnings.append(
        "CommSec: Wie in PP 0.90.0 wird die in der Brokergebühr enthaltene GST zusätzlich als Steuereinheit gespeichert. Dadurch weicht der berechnete Bruttowert vom gedruckten Handelswert ab."
      )
    }
    return result
  } catch {
    var failed = ImportPreview(source: commSecIssuer)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private func commSecDay(_ input: String) throws -> String {
  let parts = input.split(separator: "/")
  guard parts.count == 3, let day = Int(parts[0]), let month = Int(parts[1]) else {
    throw PortfolioIOError.invalid("CommSec: ungültiges australisches Datum")
  }
  return try importDate(String(parts[2]) + String(format: "-%02d-%02d", month, day))
}
