import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let tradeRowStart = "^\(degiroDay) [0-9]{2}:[0-9]{2}(?: |$)"
private let reportStart = "^\(degiroDay) [0-9]{2}:[0-9]{2} .* \(degiroISIN) .*$"
private let continuation = #"^[A-Z0-9(][A-Z0-9 .,&'’()/+\-]*$"#

private func degiroTradeContinuation(_ lines: [String], after index: Int) -> String {
  let prefixes = [
    "Date Time Product ISIN", "exchange Venue Quantity", "rate Fee", "Date Heure Produit Code ISIN",
    "Datum Uhrzeit Produkt ISIN", "User name:", "Benutzername:", "Page ", "Seite ",
    "flatexDEGIRO Bank",
    "SE is primarily supervised", "with DNB", "DEGIRO B.V.", "Mr ", "Ms ", "Mrs ", "Herr ", "Frau ",
  ]
  var names: [String] = []
  var inPageHeader = false
  var previous = lines[index]
  for line in lines.dropFirst(index + 1) {
    if regexFirst(line, reportStart) != nil { break }
    if line == "Transaction" || prefixes.contains(where: line.hasPrefix) {
      inPageHeader = true
      previous = line
      continue
    }
    let columnCurrency =
      regexFirst(line, #"^[A-Z]{3}$"#) != nil
      && ["AutoFX", "party fees", "Total", "parties", "Gesamt"].contains(where: previous.contains)
    if inPageHeader {
      if columnCurrency { inPageHeader = false }
      if !line.isEmpty { previous = line }
      continue
    }
    guard !line.isEmpty, !columnCurrency, regexFirst(line, continuation) != nil else { break }
    names.append(line)
    previous = line
  }
  return names.joined(separator: " ")
}

func appendDegiroTrades(_ text: String, context: ImportContext, result: inout ImportPreview) throws
{
  let accountCodes = Set(
    degiroMatches(
      text,
      #"^(?![0-9]{2}-[0-9]{2}-[0-9]{4} ).*(?:Local value Value|locale|Lokalw.hrung Wert) ([A-Z]{3}) (?:Exchange|change|Wec).*$"#
    ).map { $0[1] })
  guard accountCodes.count <= 1 else { throw degiroInvalid("Mehrere Währungen im Tabellenkopf.") }
  let lines = text.components(separatedBy: "\n")
  var usedCashCurrencies: Set<String> = []
  var missingSecurityRows = 0
  for (index, line) in lines.enumerated() where regexFirst(line, tradeRowStart) != nil {
    try Task.checkCancellation()
    guard regexFirst(line, reportStart) != nil else {
      missingSecurityRows += 1
      continue
    }
    let matched = DegiroTradeLayout.layouts.lazy.compactMap { rule in
      rule.fields(in: line).map { (rule, $0) }
    }.first
    guard let (layout, row) = matched,
      let rawDate = row["date"], let time = row["time"],
      let rawName = row["name"], let isin = row["isin"], let rawShares = row["shares"],
      let securityCurrency = row["currency"], let rawAmount = row["amount"]
    else {
      throw degiroInvalid("Handelszeile \(index + 1) entspricht keiner geprüften Belegspalte.")
    }
    guard
      let currency = layout.accountFromHeader
        ? accountCodes.first : (row["currencyAccount"] ?? row["currency"])
    else {
      throw degiroInvalid("Abrechnungswährung in Zeile \(index + 1) fehlt.")
    }
    let suffix = degiroTradeContinuation(lines, after: index)
    let name = suffix.isEmpty ? rawName : rawName + " " + suffix
    let security = try degiroSecurity(
      &result, context, name: name, isin: isin, currency: securityCurrency)
    let net = abs(try degiroNumber(rawAmount))
    let shares = abs(
      try degiroNumber(
        rawShares, locale: layout.sharesFromNetLocale ? degiroLocale(rawAmount) : nil))
    let sell = rawShares.hasPrefix("-")
    let date = try degiroDate(rawDate, time: time)
    guard shares > 0 else {
      throw degiroInvalid("Stückzahl in Handelszeile \(index + 1) ist null.")
    }
    if net == 0 {
      guard sell else {
        throw degiroInvalid("Einlieferung ohne Anschaffungswert in Zeile \(index + 1).")
      }
      try appendImportTransaction(
        &result, context, type: "DELIVERY_OUTBOUND", date: date, amount: "0",
        currency: securityCurrency, shares: decimalString(shares), securityID: security.id)
      continue
    }
    guard (row["netSign"] == "-") != sell else {
      throw degiroInvalid("Kauf/Verkauf und Vorzeichen des Kontobetrags widersprechen sich in Zeile \(index + 1).")
    }
    usedCashCurrencies.insert(currency)
    guard usedCashCurrencies.count == 1 else {
      throw degiroInvalid("Bericht enthält Buchungen für mehrere Verrechnungskontowährungen.")
    }

    let standardFee = try row["fee"].flatMap { $0.isEmpty ? nil : $0 }.map { abs(try degiroNumber($0)) } ?? 0
    let fxFee = try row["fxFee"].map { abs(try degiroNumber($0)) } ?? 0
    var units: [TransactionUnit] = []
    let sign: Decimal = sell ? -1 : 1
    let derivedGross: Decimal
    if layout.usesPrintedGross, let rawGross = row["gross"] {
      let gross = abs(try degiroNumber(rawGross))
      let included =
        abs(net - (gross + sign * (fxFee + standardFee)))
        < abs(net - (gross + sign * standardFee))
      if included {
        units.append(.init(type: "FEE", amount: decimalString(fxFee), currency: currency))
      }
      let delta = abs(net - (gross + sign * (standardFee + (included ? fxFee : 0))))
      guard delta <= Decimal(string: "0.01")! else {
        throw degiroInvalid("Kurswert, Kosten und Netto widersprechen sich in Zeile \(index + 1).")
      }
      derivedGross = gross
    } else {
      derivedGross = net - sign * standardFee
    }
    if row["fee"] != nil {
      guard row["currencyFee"] == nil || row["currencyFee"] == currency else {
        throw degiroInvalid("Gebührenwährung widerspricht der Abrechnungswährung.")
      }
      units.append(.init(type: "FEE", amount: decimalString(standardFee), currency: currency))
    }
    if let rawRate = row["exchangeRate"], let rawForeign = row["amountFx"] {
      let rate = try degiroRateInverse(try degiroNumber(rawRate))
      let foreign = abs(try degiroNumber(rawForeign))
      guard currency != securityCurrency, derivedGross > 0, foreign > 0 else {
        throw degiroInvalid("Fremdwährungsbrutto ist nicht belegbar.")
      }
      let margin = Decimal(string: "0.003")!
      let low = rounded(foreign * (rate - margin))
      let high = rounded(foreign * (rate + margin))
      let cent = Decimal(string: "0.01")!
      let lowerForeign = rounded((derivedGross - cent) / rate, mode: .bankers)
      let upperForeign = rounded((derivedGross + cent) / rate, mode: .bankers)
      guard (low...high).contains(derivedGross) || (lowerForeign...upperForeign).contains(foreign)
      else {
        throw degiroInvalid("Devisenkurs widerspricht dem Bruttowert in Zeile \(index + 1).")
      }
      units.append(
        .init(
          type: "GROSS_VALUE", amount: decimalString(derivedGross), currency: currency,
          forexAmount: decimalString(foreign), forexCurrency: securityCurrency,
          exchangeRate: decimalString(rate)))
    }
    try appendImportTransaction(
      &result, context, type: sell ? "SELL" : "BUY", date: date, amount: decimalString(net),
      currency: currency, shares: decimalString(shares), securityID: security.id, units: units)
  }
  if missingSecurityRows > 0 {
    result.warnings.append(
      "DEGIRO: Handelszeilen ohne verwendbare ISIN ausgelassen (\(missingSecurityRows)). Prüfe die betroffenen Positionen anhand der Originalabrechnungen.")
  }
}
