import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

struct DABPosition {
  let name: String
  let isin: String
  let currency: String
  let shares: Decimal
}

func dabTradePosition(_ text: String) throws -> DABPosition {
  let heading = try dabOne(
    text, #"^Gattungsbezeichnung(?: F.lligkeit n.ch\. Zinstermin)? ISIN$"#, "Gattungsüberschrift")
  guard let range = text.range(of: heading[0]) else { throw dabInvalid("Gattung fehlt.") }
  let tail = String(text[range.upperBound...]).trimmingCharacters(in: .newlines)
  let lines = tail.components(separatedBy: "\n")
  guard let first = lines.first,
    let identifier = regexFirst(first, "^(.*) (\(dabID))$"),
    let rowIndex = lines.prefix(5).firstIndex(where: {
      regexFirst($0, #"^(?:STK [0-9.,]+ [A-Z]{3} [0-9.,]+|[A-Z]{3} [0-9.,]+ [0-9.,]+ %)$"#) != nil
    }),
    let price = regexFirst(
      lines[rowIndex], #"^([A-Z]{3}) ([0-9.,]+) (?:([A-Z]{3}) )?([0-9.,]+)( %)?$"#)
  else { throw dabInvalid("Handelsposition fehlt.") }
  let bond = price[1] != "STK"
  var name = identifier[1]
  if heading[0].contains("Fälligkeit") || heading[0].contains("Falligkeit") {
    name = name.replacingOccurrences(
      of: #"(?: [0-9]{2}\.[0-9]{2}\.[0-9]{2,4}){1,2}$"#, with: "", options: .regularExpression)
    if rowIndex > 1, !lines[1].hasPrefix("Nominal") {
      name += " " + lines[1]
    }
  }
  return .init(
    name: name, isin: identifier[2], currency: bond ? price[1] : price[3],
    shares: try dabNumber(price[2]) / (bond ? 100 : 1))
}

private let dabTradeHead = #"^(Kauf|(?:Spitze )?Verkauf|Gesamtf.lligkeit) .*"#

func appendDABTrades(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
  var blocks: [String] = []
  var current: [String] = []
  for line in text.components(separatedBy: "\n") {
    if regexFirst(line, dabTradeHead) != nil, !current.isEmpty {
      blocks.append(current.joined(separator: "\n"))
      current = []
    }
    if !current.isEmpty || regexFirst(line, dabTradeHead) != nil { current.append(line) }
  }
  if !current.isEmpty { blocks.append(current.joined(separator: "\n")) }
  guard !blocks.isEmpty else { throw dabInvalid("Keine Handelsabschnitte.") }
  var refunds: [(Security, DABPosition, DABMoney, String, DABFX?)] = []
  for block in blocks {
    try Task.checkCancellation()
    let pos = try dabTradePosition(block)
    let header = try dabOne(block, dabTradeHead, "Handelsart")
    let type = header[1] == "Kauf" ? "BUY" : "SELL"
    let booked = try dabOne(
      block,
      "^(\(dabDay)) +[0-9]+ +(?:([A-Z]{3})/([A-Z]{3}) +([0-9.,]+) +)?([A-Z]{3}) +([0-9.,]+)$",
      "Kontobuchung")
    let net = DABMoney(currency: booked[5], amount: try dabAmount(booked[6]))
    let day = dabFirst(block, "^Handelstag (\(dabDay)) +")?[1] ?? booked[1]
    let time = dabFirst(block, #"^Handelszeit ([0-9]{2}:[0-9]{2})"#)?[1]
    let date = try importDate(day + (time.map { " " + $0 } ?? ""))
    let price = try dabOne(block, #"^.* Kurswert +([A-Z]{3}) +([0-9.,]+)-?$"#, "Kurswert")
    let statedGross = DABMoney(currency: price[1], amount: try dabAmount(price[2]))
    let fx: DABFX? =
      booked[2].isEmpty
      ? nil
      : try DABFX(base: booked[2], term: booked[3], raw: booked[4])
    let printedInBookingCurrency =
      try fx?.convert(statedGross, to: net.currency) ?? statedGross.amount
    let security = try dabSecurity(
      &result, context, name: pos.name, isin: pos.isin, currency: pos.currency)
    var units: [TransactionUnit] = []
    if net.currency != security.currency {
      guard let fx, statedGross.currency == security.currency else {
        throw dabInvalid("Handels-FX benötigt belegten Kurswert in Wertpapierwährung.")
      }
      units.append(
        try fx.unit(
          "GROSS_VALUE", money: statedGross, target: net.currency,
          securityCurrency: security.currency))
    }
    units += try dabCostUnits(
      block, currency: net.currency, securityCurrency: security.currency, fx: fx)
    let costs = units.filter { $0.type == "TAX" || $0.type == "FEE" }
      .reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let gross = net.amount + (type == "BUY" ? -costs : costs)
    let couponRow = dabFirst(block, #"^.* St.ckzinsen +([A-Z]{3}) +([0-9.,]+)-?$"#)
    let coupon: Decimal
    if let couponRow {
      guard couponRow[1] == net.currency else {
        throw dabInvalid("Stückzinswährung widerspricht dem Beleg.")
      }
      coupon = try dabAmount(couponRow[2])
    } else {
      coupon = 0
    }
    let expected = printedInBookingCurrency + coupon
    guard statedGross.currency == net.currency || fx != nil,
      abs(gross - expected) <= (fx == nil ? 0 : Decimal(string: "0.01")!)
    else { throw dabInvalid("Kurswert, Kosten und Nettobuchung widersprechen sich.") }
    if coupon != 0 {
      result.warnings.append("DAB: Stückzinsen sind wie in PP im Handelsbrutto enthalten.")
    }
    try dabAdjustGross(&units, to: gross)
    try appendImportTransaction(
      &result, context, type: type, date: date, amount: decimalString(net.amount),
      currency: net.currency, shares: decimalString(pos.shares), securityID: security.id,
      units: units, note: dabNote(block))
    if dabFirst(block, #"^zu versteuern \(negativ\) "#) != nil,
      let refund = dabFirst(block, "^\(dabDay) +[0-9]+ +[0-9]+ +([A-Z]{3}) +([0-9.,]+)$")
    {
      let value = try dabAmount(refund[2])
      try dabCheckTaxAmount(block, amount: value, currency: refund[1])
      if value > 0 {
        refunds.append((security, pos, DABMoney(currency: refund[1], amount: value), day, fx))
      }
    }
  }

  for (security, pos, refund, day, fx) in refunds {
    var units: [TransactionUnit] = []
    if let fx, refund.currency != pos.currency {
      let original = DABMoney(
        currency: pos.currency, amount: try fx.convert(refund, to: pos.currency))
      units.append(
        try fx.unit(
          "GROSS_VALUE", money: original, target: refund.currency, securityCurrency: pos.currency))
      units[0].amount = decimalString(refund.amount)
    }
    try appendImportTransaction(
      &result, context, type: "TAX_REFUND", date: try importDate(day),
      amount: decimalString(refund.amount), currency: refund.currency,
      shares: decimalString(pos.shares), securityID: security.id, units: units)
  }
}
