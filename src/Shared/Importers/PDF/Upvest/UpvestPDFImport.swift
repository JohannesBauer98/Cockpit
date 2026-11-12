import ImportKit
// SPDX-License-Identifier: EPL-1.0
// EUR securities statements based on UpvestPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let upvestIssuer = #"^[ \t]*Upvest Securities GmbH(?:[,; ]|$)"#
private let upvestHeading = #"^[ \t]*Wertpapierabrechnung[ \t]*$"#
private let upvestNumber = #"[0-9.,]+"#
private let upvestDate = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#

func isUpvestDocument(_ raw: String) -> Bool {
  regexFirst(raw, upvestIssuer, options: .anchorsMatchLines) != nil
    && regexFirst(raw, upvestHeading, options: .anchorsMatchLines) != nil
}

func parseUpvestPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let source = "Upvest Securities GmbH"
  var result = ImportPreview(source: source)
  do {
    guard isUpvestDocument(raw) else {
      throw PortfolioIOError.invalid("Upvest: Absender oder Wertpapierabrechnung fehlt")
    }
    let lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter {
        !$0.isEmpty
      }
    let headings = lines.indices.filter { lines[$0] == "Wertpapierabrechnung" }
    guard headings.count == 1, let heading = headings.first, heading + 1 < lines.count else {
      throw PortfolioIOError.invalid("Upvest: keine eindeutige deutsche Wertpapierabrechnung")
    }

    // Bilingual documents show the same statement in English first.
    let settlement = Array(lines[heading...])
    let bought = settlement[1] == "Kauf"
    guard bought || settlement[1] == "Verkauf",
      !settlement.contains(where: { $0.hasPrefix("Storno") || $0.hasPrefix("Korrektur") })
    else {
      throw PortfolioIOError.invalid(
        "Upvest: Handelsrichtung oder Abrechnungsart ist nicht unterstützt")
    }
    let confirmations = settlement.compactMap {
      regexFirst($0, #"^Wir haben für Sie (gekauft|verkauft)(?: |$)"#)
    }
    guard confirmations.map({ $0[1] }) == [bought ? "gekauft" : "verkauft"] else {
      throw PortfolioIOError.invalid("Upvest: Handelsrichtung widerspricht der Bestätigung")
    }
    let positions = settlement.indices.filter { settlement[$0] == "Wertpapier ISIN" }
    guard positions.count == 1, let position = positions.first, position + 3 < settlement.count,
      let identity = regexFirst(settlement[position + 1], #"^(.+) ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#),
      settlement[position + 2] == "Nominal/Anzahl Kurs Kurswert",
      let quantity = regexFirst(
        settlement[position + 3],
        #"^(\#(upvestNumber)) Stück (\#(upvestNumber)) EUR (\#(upvestNumber)) EUR$"#)
    else {
      throw PortfolioIOError.invalid("Upvest: eindeutige Wertpapierposition in EUR fehlt")
    }

    let shares = try importNumber(quantity[1], locale: "de", precision: 8)
    let price = decimalValue(try importNumber(quantity[2], locale: "de"))
    let gross = try upvestAmount(quantity[3])
    guard decimalValue(shares) > 0, price > 0, gross > 0 else {
      throw PortfolioIOError.invalid("Upvest: Stückzahl, Kurs und Kurswert müssen positiv sein")
    }
    let dates = settlement.compactMap {
      regexFirst($0, #"^Handelsdatum, Uhrzeit: (\#(upvestDate)) ([0-9]{2}:[0-9]{2}:[0-9]{2})$"#)
    }
    let valueHeadings = settlement.indices.filter { settlement[$0].hasPrefix("Valuta Betrag zu ") }
    guard dates.count == 1, valueHeadings.count == 1, let valueHeading = valueHeadings.first,
      valueHeading + 1 < settlement.count,
      settlement[valueHeading]
        == (bought ? "Valuta Betrag zu Ihren Lasten" : "Valuta Betrag zu Ihren Gunsten"),
      let value = regexFirst(
        settlement[valueHeading + 1], #"^(\#(upvestDate)) (\#(upvestNumber)) EUR$"#)
    else {
      throw PortfolioIOError.invalid("Upvest: Handelsdatum oder eindeutiger EUR-Valutabetrag fehlt")
    }

    let date = try importDate(dates[0][1] + " " + dates[0][2])
    let valueDate = try importDate(value[1])
    let net = try upvestAmount(value[2])
    let units = try upvestTaxes(settlement, through: valueHeading, gross: gross)
    let taxes = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard net > 0, valueDate.prefix(10) >= date.prefix(10), net == gross + (bought ? taxes : -taxes)
    else {
      throw PortfolioIOError.invalid(
        "Upvest: Kurswert, Steuer, Valutadatum oder Nettobetrag widersprechen sich")
    }

    let note = try upvestNote(settlement)
    let security = try importSecurity(
      &result, context, name: identity[1], isin: identity[2], currency: "EUR")
    guard security.currency == "EUR" else {
      throw PortfolioIOError.invalid(
        "Upvest: vorhandene Wertpapierwährung stimmt nicht mit EUR überein")
    }
    try appendImportTransaction(
      &result, context, type: bought ? "BUY" : "SELL", date: date, amount: decimalString(net),
      currency: "EUR", shares: shares, securityID: security.id, units: units, note: note)
    return result
  } catch {
    var failed = ImportPreview(source: source)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private func upvestAmount(_ text: String) throws -> Decimal {
  decimalValue(try importNumber(text, locale: "de", precision: 2))
}

private func upvestTaxes(_ lines: [String], through valueHeading: Int, gross: Decimal) throws
  -> [TransactionUnit]
{
  let headings = lines.indices.filter { lines[$0] == "Abrechnung" }
  if headings.isEmpty {
    guard
      !lines.contains(where: {
        regexFirst($0, #"^(?:Kurswert|Kapitalertragssteuer|Solidaritätszuschlag|Kirchensteuer):"#)
          != nil
      })
    else {
      throw PortfolioIOError.invalid("Upvest: Steuerzeilen außerhalb der Abrechnung")
    }
    return []
  }
  guard headings.count == 1, let heading = headings.first, heading < valueHeading else {
    throw PortfolioIOError.invalid("Upvest: Steuern sind keiner eindeutigen Abrechnung zugeordnet")
  }
  let bookingLine = #"^(?:Kurswert|Kapitalertragssteuer|Solidaritätszuschlag|Kirchensteuer):"#
  guard !lines[..<heading].contains(where: { regexFirst($0, bookingLine) != nil }),
    !lines[valueHeading...].contains(where: { regexFirst($0, bookingLine) != nil })
  else {
    throw PortfolioIOError.invalid("Upvest: Kosten oder Steuern außerhalb der Abrechnung")
  }
  let entries = lines[(heading + 1)..<valueHeading]
  let printed = entries.compactMap { regexFirst($0, #"^Kurswert: (\#(upvestNumber)) EUR$"#) }
  guard printed.count == 1, try upvestAmount(printed[0][1]) == gross else {
    throw PortfolioIOError.invalid("Upvest: Kurswert der Abrechnung widerspricht der Position")
  }

  var seen: Set<String> = []
  var units: [TransactionUnit] = []
  for row in entries where !row.hasPrefix("Kurswert: ") {
    guard
      let tax = regexFirst(
        row, #"^(Kapitalertragssteuer|Solidaritätszuschlag|Kirchensteuer): (\#(upvestNumber)) EUR$"#
      ),
      seen.insert(tax[1]).inserted
    else {
      throw PortfolioIOError.invalid("Upvest: unbekannte oder doppelte Kosten- oder Steuerzeile")
    }
    let amount = try upvestAmount(tax[2])
    units.append(TransactionUnit(type: "TAX", amount: decimalString(amount), currency: "EUR"))
  }
  return units
}

private func upvestNote(_ lines: [String]) throws -> String? {
  let headings = lines.indices.filter { lines[$0] == "Abrechnungsnummer" }
  guard !headings.isEmpty else { return nil }
  guard headings.count == 1, let heading = headings.first, heading + 1 < lines.count,
    let reference = regexFirst(lines[heading + 1], #"^.* ([a-z0-9-]+)$"#)
  else {
    throw PortfolioIOError.invalid("Upvest: Abrechnungsnummer fehlt oder ist mehrdeutig")
  }
  return "Abr.-Nr.: " + reference[1]
}
