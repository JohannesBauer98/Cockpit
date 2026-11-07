import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: FILFondbankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let filSource = "FIL Fondsbank"
private let filIssuer = #"(?m)^\h*FIL Fondsbank GmbH(?:\h|,|$)"#
private let filTradeHead = #"(Splittkauf|Splitkauf|Wiederanlage|Kauf|Verkauf|Entgeltbelastung)"#
private let filIndividualHead = "Steuerliche Informationen (Einzeltransaktion)"
private let filDividendHead = "^Fondsname .+ Datum der Aussch.ttung \(filDate)$"
private let filPositionRow = "^\(filTradeHead)(?: Betrag)? (.+) \(filMoney) \(filNumber) ([A-Z]{3}) ([+-]?\(filNumber))$"
private let filOrderRow = "^(\\d+) ([A-Z0-9]+) / ([A-Z0-9]+)(?: (\(filNumber)) ([A-Z]{3}))? (\(filDate)) \(filNumber)$"

func isFILFondbankDocument(_ raw: String) -> Bool {
  regexFirst(raw, filIssuer) != nil
}

func parseFILFondbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: filSource)
  do {
    let lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { line in
      line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    let text = lines.joined(separator: "\n")
    guard regexFirst(text, filIssuer) != nil else { throw filError("Bankabsender fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) == nil else {
      throw filError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let starts = lines.indices.filter { index in
      let line = lines[index]
      return line == filIndividualHead || regexFirst(line, filPositionRow) != nil
        || regexFirst(line, filDividendHead) != nil
    }
    let documentOrders = regexMatches(text, filOrderRow, options: .anchorsMatchLines).count
    let tableOrders = starts.filter { regexFirst(lines[$0], filPositionRow) != nil }.count
    guard !starts.isEmpty, tableOrders == documentOrders else {
      throw filError("Mindestens eine Fondsabrechnung ist unvollständig oder unbekannt.")
    }

    var bookings: [FILBooking] = []
    for (index, start) in starts.enumerated() {
      try Task.checkCancellation()
      let end = index + 1 == starts.count ? lines.count : starts[index + 1]
      let block = lines[start..<end].joined(separator: "\n")
      if lines[start] == filIndividualHead {
        bookings.append(try filIndividual(block, context: context, preview: &preview))
      } else if regexFirst(lines[start], filDividendHead) != nil {
        bookings.append(try filDividend(block, context: context, preview: &preview))
      } else {
        let position = try FILPosition(block, context: context, preview: &preview)
        if position.kind == "Entgeltbelastung" {
          bookings += try filFeeSale(block, position: position)
        } else {
          bookings.append(try filTableTrade(block, position: position))
        }
      }
    }

    // The original blocks output regular security transactions, fee-funded sales,
    // fee debits, and distributions in that order, each in its printed order.
    for group in [FILBooking.Group.trade, .feeSale, .fee, .dividend] {
      for booking in bookings where booking.group == group {
        try appendImportTransaction(&preview, filTarget(context, booking.currency), type: booking.type,
          date: booking.date, amount: decimalString(booking.amount), currency: booking.currency, shares: booking.shares,
          securityID: booking.security.id, units: booking.units, note: booking.note)
      }
    }
  } catch {
    preview = ImportPreview(source: filSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

struct FILBooking {
  enum Group { case trade, feeSale, fee, dividend }
  let group: Group
  let type: String
  let date: String
  let amount: Decimal
  let currency: String
  let shares: String
  let security: Security
  let units: [TransactionUnit]
  let note: String?
}

struct FILPosition {
  let kind: String
  let security: Security
  let shares: String
  let amount: Decimal
  let currency: String
  let date: String
  let order: String
  let fx: FILFX?

  init(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
    let row = try filMatch(text, filPositionRow, "Fondsposition")
    let identifiers = try filMatch(text, filOrderRow, "Auftragsnummer und Wertpapierkennungen")
    kind = row[1]
    let isSale = kind == "Verkauf" || kind == "Entgeltbelastung"
    guard row[6].hasPrefix("-") == isSale else {
      throw filError("Vorzeichen der Stückzahl passt nicht zur Buchungsart.")
    }
    shares = absolute(try importNumber(row[6], locale: "de"))
    amount = try filValue(row[3])
    currency = row[4]
    order = "Auftrags-Nr. " + identifiers[1]
    let clock = try filOptional(text, "^Handelsuhrzeit (\\d{2}:\\d{2}:\\d{2})$", "Handelsuhrzeit")
    date = try importDate(identifiers[6] + (clock.map { " " + $0[1] } ?? ""))
    let labels = [identifiers[2], identifiers[3]]
    guard let isin = labels.first(where: { regexFirst($0, "^\(filISIN)$") != nil }),
          let wkn = labels.first(where: { regexFirst($0, "^\(filWKN)$") != nil }) else {
      throw filError("WKN und ISIN fehlen.")
    }
    security = try importSecurity(&preview, context, name: row[2], isin: isin, wkn: wkn, currency: row[5])
    if identifiers[4].isEmpty {
      guard row[5] == currency else { throw filError("Devisenkurs der Fondsposition fehlt.") }
      fx = nil
    } else {
      guard identifiers[5] == row[5], row[5] != currency else { throw filError("Währung des Devisenkurses ist unklar.") }
      fx = try FILFX(base: currency, foreign: identifiers[5], raw: identifiers[4])
    }
  }
}

private func filTableTrade(_ text: String, position: FILPosition) throws -> FILBooking {
  let sell = position.kind == "Verkauf"
  let net = try filMatch(text, "^(?:Abrechnungsbetrag|Auszahlungsbetrag) \(filMoney)$", "Aus- oder Abrechnungsbetrag")
  guard net[2] == position.currency else { throw filError("Währung des Zahlbetrags weicht von der Fondsposition ab.") }
  let amount = try filValue(net[1])
  var units = try filUnits(text, sale: sell, currency: net[2], fx: position.fx)
  let charges = filCharges(units)
  let gross = amount + (sell ? charges : -charges)
  guard gross >= 0, position.amount == gross || (!sell && position.amount == amount) else {
    throw filError("Kurswert, Abzüge und Zahlbetrag sind nicht miteinander vereinbar.")
  }
  if let fx = position.fx {
    let displayed = try filMatch(text, "^.+ (\(filNumber)) \(fx.foreign) \(filNumber) [A-Z]{3} \(filNumber)$",
                                  "Währungsbetrag der Fondsposition")
    let foreignAmount = try filValue(displayed[1])
    let printedBase = rounded(foreignAmount / fx.quote)
    let cent = Decimal(string: "0.01")!
    guard abs(printedBase - gross) <= cent || abs(printedBase - position.amount) <= cent else {
      throw filError("Währungsbetrag und Devisenkurs widersprechen der Fondsposition.")
    }
    if let unit = try fx.gross(baseAmount: gross, foreignAmount: foreignAmount, security: position.security,
                               correctTradeGross: printedBase != gross) {
      if printedBase == gross { units.insert(unit, at: 0) }
      else { units.append(unit) }
    }
  }
  let suffix: String?
  switch position.kind {
  case "Splittkauf", "Splitkauf": suffix = "Splitkauf"
  case "Wiederanlage": suffix = "Wiederanlage"
  default: suffix = nil
  }
  return FILBooking(group: .trade, type: sell ? "SELL" : "BUY", date: position.date, amount: amount,
    currency: net[2], shares: position.shares, security: position.security, units: units,
    note: position.order + (suffix.map { " | " + $0 } ?? ""))
}

private func filIndividual(_ text: String, context: ImportContext, preview: inout ImportPreview) throws -> FILBooking {
  let header = try filMatch(text, "^(\(filDate)): (Kauf(?: aus VL-Sparplan)?|Gesamtverkauf)$", "Einzeltransaktion")
  let position = try filMatch(text, "^Fondsname \\(WKN / ISIN\\) (.+) \\(\(filWKN) / \(filISIN)\\)$", "Fondsposition")
  let price = try filMatch(text, "^Abrechnungspreis \(filNumber) ([A-Z]{3})$", "Abrechnungspreis")[1]
  let net = try filMatch(text, "^(?:Abrechnungsbetrag|Auszahlungsbetrag) \(filMoney)(?: \\((?:inkl|exkl)\\. Kosten\\))?$",
                        "Abrechnungsbetrag")
  let shares = try filMatch(text, "^Anteile (\(filNumber))$", "Stückzahl")[1]
  let order = try filMatch(text, "^Auftragsnummer (\\d+)$", "Auftragsnummer")[1]
  let sale = header[2] == "Gesamtverkauf"
  let security = try importSecurity(&preview, context, name: position[1], isin: position[3], wkn: position[2], currency: price)
  let amount = try filValue(net[1])
  let quote = try filOptional(text, "^Devisenkurs (\(filNumber))$", "Devisenkurs")
  var fx: FILFX?
  var printedForeign: Decimal?
  if let quote {
    fx = try FILFX(base: net[2], foreign: price, raw: quote[1])
    let display = try filMatch(text, "^(\(filNumber)) \(price)$", "Währungsbetrag")
    printedForeign = try filValue(display[1])
  } else if price != net[2] {
    throw filError("Devisenkurs der Einzeltransaktion fehlt.")
  }
  let otherFees = regexMatches(text,
    "^(?:Entgelt \(filMoney) \\(Transaktionskosten\\)|Ausgabeaufschlag in EUR \(filMoney)(?: .+)?)$",
    options: .anchorsMatchLines)
  for fee in otherFees {
    let amount = fee[1].isEmpty ? fee[3] : fee[1]
    guard try filValue(amount) == 0 else {
      throw filError("Zusätzliches Entgelt der Einzeltransaktion ist nicht eindeutig im Zahlbetrag enthalten.")
    }
  }
  var units = try filUnits(text, sale: sale, currency: net[2], fx: fx)
  if let fx, let printedForeign {
    let rawForeign = rounded(amount * fx.quote)
    guard rawForeign == printedForeign else { throw filError("Devisenkurs und Währungsbetrag widersprechen sich.") }
    let gross = amount + (sale ? filCharges(units) : -filCharges(units))
    if let unit = try fx.gross(baseAmount: gross, foreignAmount: rawForeign, security: security,
                               correctTradeGross: gross != amount) {
      if gross == amount { units.insert(unit, at: 0) }
      else { units.append(unit) }
    }
  }
  return FILBooking(group: .trade, type: sale ? "SELL" : "BUY", date: try importDate(header[1]), amount: amount,
    currency: net[2], shares: try importNumber(shares, locale: "de"), security: security,
    units: units, note: "Auftrags-Nr. " + order)
}

private func filDividend(_ text: String, context: ImportContext, preview: inout ImportPreview) throws -> FILBooking {
  let header = try filMatch(text, "^Fondsname (.+) Datum der Aussch.ttung (\(filDate))$", "Ausschüttung")
  let id = try filMatch(text, "^WKN / ISIN \(filWKN) / \(filISIN)(?: (Turnus .+))?$", "Wertpapierkennungen")
  let gross = try filMatch(text, "^Aussch.ttung(?: vor Teilfreistellung)? \(filNumber) [A-Z]{3} \(filMoney)$", "Bruttoausschüttung")
  let net = try filMatch(text, "^(?:Folgender Betrag .+ .berwiesen|zur Wiederanlage zur Verf.gung stehend) \(filMoney)$",
                         "Ausschüttungsbetrag")
  let quantity = try filMatch(text, "^.+ Anteilsbestand per \(filDate) (\(filNumber)) St\\.$", "Anteilsbestand")
  guard gross[2] == net[2] else { throw filError("Währungen der Ausschüttung widersprechen sich.") }
  let security = try importSecurity(&preview, context, name: header[1], isin: id[2], wkn: id[1], currency: gross[2])
  let units = try filUnits(text, sale: false, currency: net[2], fx: nil)
  let amount = try filValue(net[1])
  guard try amount + filCharges(units) == filValue(gross[1]) else {
    throw filError("Ausschüttung, Abzüge und Gutschrift stimmen nicht überein.")
  }
  return FILBooking(group: .dividend, type: "DIVIDENDS", date: try importDate(header[2]), amount: amount, currency: net[2],
    shares: try importNumber(quantity[1], locale: "de"), security: security, units: units, note: id[3].isEmpty ? nil : id[3])
}
