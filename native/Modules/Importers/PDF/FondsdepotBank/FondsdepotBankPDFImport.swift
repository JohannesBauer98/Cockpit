import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: FondsdepotBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let fdbSource = "Fondsdepot Bank"
private let fdbIssuer = #"(?m)^\h*Fondsdepot Bank(?: GmbH)? (?:[–-] Amtsgericht|Telefon:)"#
private let fdbName = #"(?m)^Fondsbezeichnung: (.+)$"#
private let fdbIdentity = #"(?m)^ISIN/WKN: ([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})(?: |$)"#
private let fdbTrade = "^(Kauf|Wiederanlage|Verkauf|Gebührenverkauf) \(fdbMoney) (\(fdbDay)) \(fdbNumber) ([A-Z]{3}) ([+-])(\(fdbNumber))$"

func isFondsdepotBankDocument(_ raw: String) -> Bool {
  regexFirst(raw, fdbIssuer) != nil
}

func parseFondsdepotBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: fdbSource)
  do {
    let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
      .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { line in
      line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    let text = lines.joined(separator: "\n")
    guard regexFirst(text, fdbIssuer) != nil else { throw fdbError("Bankabsender fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) == nil else {
      throw fdbError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let names = Set(regexMatches(text, fdbName).map { $0[1] })
    let identifiers = Set(regexMatches(text, fdbIdentity).map { Array($0[1...2]) })
    guard names.count == 1, identifiers.count == 1,
          let name = names.first, let ids = identifiers.first else {
      throw fdbError("Fondsbezeichnung, WKN und ISIN müssen im ganzen Beleg eindeutig sein.")
    }
    let asset = FDBAsset(name: name, isin: ids[0], wkn: ids[1])
    let depot = regexFirst(text, #"(?m)^Depotabrechnung Auszug Nr\."#) != nil
    let dividend = regexFirst(text, "(?m)^Ausschüttung per \(fdbDay)$") != nil
    guard depot != dividend else { throw fdbError("Unbekannter oder gemischter Belegtyp.") }

    let rows = try depot
      ? fdbTrades(lines, asset: asset, context: context, preview: &preview)
      : fdbDividend(text, asset: asset, context: context, preview: &preview)
    for booking in rows {
      let target = try fdbTarget(context, booking.currency)
      try appendImportTransaction(&preview, target, type: booking.type, date: booking.date,
        amount: decimalString(booking.amount), currency: booking.currency, shares: booking.shares,
        securityID: booking.asset.id, units: booking.units, note: booking.note)
      if let exDate = booking.exDate { preview.transactions[preview.transactions.count - 1].exDate = exDate }
    }
  } catch {
    preview = ImportPreview(source: fdbSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

private struct FDBAsset {
  let name: String
  let isin: String
  let wkn: String

  func resolve(_ context: ImportContext, currency: String, preview: inout ImportPreview) throws -> Security {
    try importSecurity(&preview, context, name: name, isin: isin, wkn: wkn, currency: currency)
  }
}

private struct FDBBooking {
  let type: String
  let date: String
  let amount: Decimal
  let currency: String
  let shares: String
  let asset: Security
  var units: [TransactionUnit] = []
  var note: String?
  var exDate: String?
}

private func fdbTrades(_ lines: [String], asset: FDBAsset, context: ImportContext,
                       preview: inout ImportPreview) throws -> [FDBBooking] {
  let starts = lines.indices.filter { regexFirst(lines[$0], "^(Kauf|Wiederanlage|Verkauf|Gebührenverkauf) \(fdbNumber)(?: |$)") != nil }
  let heading = "^(?:Kauf|Wiederanlage|Verkauf|Gebührenverkauf) |^.+ \(fdbMoney) \(fdbDay) \(fdbNumber) [A-Z]{3} [+-]\(fdbNumber)$"
  guard !starts.isEmpty, lines.filter({ regexFirst($0, heading) != nil }).count == starts.count else {
    throw fdbError("Mindestens eine Transaktionszeile ist unvollständig oder unbekannt.")
  }
  var bookings: [FDBBooking] = []
  for (index, start) in starts.enumerated() {
    try Task.checkCancellation()
    let end = index + 1 == starts.count ? lines.endIndex : starts[index + 1]
    let trade = try fdbMatch(lines[start], fdbTrade, "Transaktionszeile")
    let outgoing = trade[1] == "Verkauf" || trade[1] == "Gebührenverkauf"
    guard outgoing == (trade[6] == "-") else { throw fdbError("Stückzahlvorzeichen und Buchungsart widersprechen sich.") }
    let security = try asset.resolve(context, currency: trade[5], preview: &preview)
    let date = try importDate(trade[4])
    let shares = try importNumber(trade[7], locale: "de")
    if outgoing {
      let block = lines[start..<end].joined(separator: "\n")
      bookings += try fdbSale(block, trade: trade, security: security, date: date, shares: shares)
    } else {
      guard start + 2 < end else { throw fdbError("Einzahlbetrag oder Entgeltzeile fehlt.") }
      bookings.append(try fdbPurchase(lines[start + 1], lines[start + 2], trade: trade, security: security,
                                      date: date, shares: shares))
    }
  }
  return ["BUY", "SELL", "FEES", "TAX_REFUND"].flatMap { type in bookings.filter { $0.type == type } }
}

private func fdbPurchase(_ costs: String, _ settlement: String, trade: [String], security: Security,
                         date: String, shares: String) throws -> FDBBooking {
  let foreign = trade[3] != trade[5]
  let costsPattern = "^(?:(aus Tausch|Ertrag) )?-?\(fdbMoney)"
    + (foreign ? " \(fdbMoney)" : "") + " \(fdbMoney) \(fdbNumber)$"
  let cost = try fdbMatch(costs, costsPattern, "Entgelt und Ausgabeaufschlag")
  let netPattern = "^\(fdbMoney)" + (foreign ? " (\(fdbNumber)) ([A-Z]{3})" : "")
    + "(?: \(fdbNumber) %)? \(fdbNumber)$"
  let net = try fdbMatch(settlement, netPattern, "Einzahlbetrag")
  let load = foreign ? 6 : 4
  guard net[2] == trade[3], cost[3] == net[2], cost[load + 1] == net[2],
        !foreign || (cost[5] == trade[5] && net[4] == trade[5]) else {
    throw fdbError("Währungen von Kauf, Kurs und Entgelten sind widersprüchlich.")
  }
  let amount = try fdbValue(net[1])
  let printedGross = try fdbValue(trade[2])
  let fee = try fdbValue(cost[2])
  let frontEndLoad = try fdbValue(cost[load])
  let gross = amount - fee - frontEndLoad
  guard gross >= 0, abs(amount - printedGross - fee) <= fdbCent else {
    throw fdbError("Anlagebetrag, Entgelt und Einzahlbetrag stimmen nicht überein.")
  }
  var units = [fdbUnit("FEE", fee, net[2]), fdbUnit("FEE", frontEndLoad, net[2])]
  if foreign {
    let fx = try FDBFX(base: net[2], foreign: net[4], quote: net[3])
    let originalForeign = try fdbValue(cost[4])
    guard abs(rounded(originalForeign / fx.quote) - printedGross) <= fdbCent else {
      throw fdbError("Währungsbetrag und Devisenkurs des Kaufs widersprechen sich.")
    }
    if let unit = try fx.unit(gross: gross, originalForeign: originalForeign, security: security) {
      if printedGross == gross { units.insert(unit, at: 0) }
      else { units.append(unit) }
    }
  }
  let note = cost[1] == "aus Tausch" ? "Tausch" : (trade[1] == "Wiederanlage" && cost[1] == "Ertrag" ? "Wiederanlage Ertrag" : nil)
  return FDBBooking(type: "BUY", date: date, amount: amount, currency: net[2], shares: shares,
                    asset: security, units: units, note: note)
}

private func fdbSale(_ block: String, trade: [String], security: Security, date: String, shares: String) throws -> [FDBBooking] {
  let foreign = trade[3] != trade[5]
  let grossRow = try fdbMatch(block, "^Abrechnungsbetrag" + (foreign ? " \(fdbMoney)" : "") + " \(fdbMoney)$",
                              "Abrechnungsbetrag")
  let net = try fdbMatch(block, "^Verbleibende Gutschrift" + (foreign ? " \(fdbMoney)" : "") + " \(fdbMoney)$",
                         "Verbleibende Gutschrift")
  let baseIndex = foreign ? 3 : 1
  let currency = net[baseIndex + 1]
  let gross = try fdbValue(grossRow[baseIndex])
  let amount = try fdbValue(net[baseIndex])
  guard currency == trade[3], currency == grossRow[baseIndex + 1], try gross == fdbValue(trade[2]),
        !foreign || (net[2] == trade[5] && grossRow[2] == trade[5]) else {
    throw fdbError("Währungen oder Bruttobeträge der Verkaufsabrechnung widersprechen sich.")
  }
  let salesFee = try fdbOptional(block, "^Transaktionsentgelt .+ -?\(fdbMoney)$", "Transaktionsentgelt")
  let custody = try fdbOptional(block, #"^(?:ant\. )?(Depotf.hrungsentgelt.*) inkl\. .+ "# + "-?\(fdbMoney)$",
                               "Depotführungsentgelt")
  let feeSale = trade[1] == "Gebührenverkauf"
  guard feeSale == (custody != nil), (salesFee?.last ?? currency) == currency,
        (custody?.last ?? currency) == currency else {
    throw fdbError("Depotführungsentgelt oder Währung der Gebühr fehlt.")
  }
  let taxes = try fdbTaxes(block, currency: currency)
  var units = taxes.units
  if let salesFee { units.append(try fdbUnit("FEE", fdbValue(salesFee[1]), currency)) }
  let custodyFee = try custody.map { try fdbValue($0[2]) } ?? .zero
  let saleAmount = amount + custodyFee - taxes.refund
  let reconstructed = saleAmount + fdbCharges(units)
  guard saleAmount >= 0, abs(reconstructed - gross) <= (foreign ? fdbCent : .zero) else {
    throw fdbError("Verkauf, Abzüge und verbleibende Gutschrift stimmen nicht überein.")
  }
  if foreign {
    let rate = try fdbMatch(block, "^(\(fdbNumber)) ([A-Z]{3}) \(fdbNumber)$", "Devisenkurs")
    guard rate[2] == trade[5] else { throw fdbError("Währung des Verkaufskurses fehlt.") }
    let fx = try FDBFX(base: currency, foreign: rate[2], quote: rate[1])
    let foreignGross = try fdbValue(grossRow[1])
    guard abs(rounded(foreignGross / fx.quote) - gross) <= fdbCent else {
      throw fdbError("Währungsbetrag und Devisenkurs des Verkaufs widersprechen sich.")
    }
    if let unit = try fx.unit(gross: reconstructed, originalForeign: foreignGross, security: security) {
      if reconstructed == gross { units.insert(unit, at: 0) }
      else { units.append(unit) }
    }
  }
  let swap = regexFirst(block, #"(?m)^für Tausch(?: |$)"#) != nil
  var rows = [FDBBooking(type: "SELL", date: date, amount: saleAmount, currency: currency, shares: shares,
                         asset: security, units: units, note: feeSale ? trade[1] : (swap ? "Tausch" : nil))]
  if let custody {
    rows.append(FDBBooking(type: "FEES", date: date, amount: custodyFee, currency: currency,
                           shares: shares, asset: security, note: custody[1]))
  }
  if taxes.refund > 0 {
    rows.append(FDBBooking(type: "TAX_REFUND", date: date, amount: taxes.refund, currency: currency,
                           shares: shares, asset: security))
  }
  return rows
}

private func fdbDividend(_ text: String, asset: FDBAsset, context: ImportContext,
                         preview: inout ImportPreview) throws -> [FDBBooking] {
  let dates = try fdbMatch(text, "^Ausschüttung per (\(fdbDay))$", "Ausschüttungsstichtag")
  let bookingDate = try fdbMatch(text, "^.*Datum: [^,]+, (\\d{1,2}\\.) ([^ ]+) (\\d{4})$", "Abrechnungsdatum")
  let date = try fdbGermanDate(bookingDate[1], bookingDate[2], bookingDate[3])
  let exDate = try importDate(dates[1])
  let shares = try fdbMatch(text, "^.+ Anteile (\(fdbNumber))$", "Stückzahl")[1]
  let securityCurrency = try fdbMatch(text, "^([A-Z]{3}) je Anteil [A-Z]{3} gesamt$", "Fondswährung")[1]
  let currency = try fdbMatch(text, "^Ermittlung der Gutschrift/Wiederanlage: ([A-Z]{3}) gesamt$", "Abrechnungswährung")[1]
  let gross = try fdbMatch(text, "^Ausschüttungsbetrag (\(fdbNumber))$", "Bruttoausschüttung")
  let net = try fdbMatch(text, "^Wiederanlagebetrag (\(fdbNumber))$", "Wiederanlagebetrag")
  let security = try asset.resolve(context, currency: securityCurrency, preview: &preview)
  let taxes = try fdbTaxes(text, currency: currency, implicitCurrency: true)
  let amount = try fdbValue(net[1]) - taxes.refund
  guard securityCurrency == currency, amount >= 0, try amount + fdbCharges(taxes.units) == fdbValue(gross[1]) else {
    throw fdbError("Ausschüttung, Steuern und Wiederanlagebetrag stimmen nicht überein.")
  }
  let quantity = try importNumber(shares, locale: "de")
  var rows = [FDBBooking(type: "DIVIDENDS", date: date, amount: amount, currency: currency,
    shares: quantity, asset: security, units: taxes.units, exDate: exDate)]
  if taxes.refund > 0 {
    rows.append(FDBBooking(type: "TAX_REFUND", date: date, amount: taxes.refund, currency: currency,
      shares: quantity, asset: security))
  }
  return rows
}
