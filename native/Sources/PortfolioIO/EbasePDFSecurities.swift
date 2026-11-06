// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let ebaseReference = "^Ref\\. Nr\\. (.+), Buchungsdatum (\(ebaseDate))$"

private enum EbaseBooking: String {
  case buy = #"Kauf|Ansparplan|Fondsumschichtung \(Zugang\)|Wiederanlage Fondsertrag(?= \d)"#
  case sell = #"Verkauf|Entnahmeplan|Fondsumschichtung \(Abgang\)|Entgelt Verkauf|Entgeltbelastung Verkauf"#
  case dividend = "Fondsertrag"
  case advanceTax = "Vorabpauschale"
  case inbound = "Eingang externer Übertrag"
  case outbound = "Ausgang externer Übertrag"
  case feeAssessment = "Entgeltermittlung für Depot"

  static var patterns: [Self] { [.buy, .sell, .dividend, .advanceTax, .inbound, .outbound, .feeAssessment] }
}

private struct EbaseBlock {
  let kind: EbaseBooking
  let header: String
  let text: String
  let name: String
  let date: String
  let note: String

  init(kind: EbaseBooking, lines: ArraySlice<String>) throws {
    self.kind = kind
    header = lines[lines.startIndex]
    text = lines.joined(separator: "\n")
    guard let name = lines.dropFirst().first, !name.isEmpty else { throw ebaseInvalid("Wertpapiername fehlt.") }
    self.name = name
    let ref = try ebaseMatch(text, ebaseReference, "Buchungsdatum und Referenz")
    date = try importDate(ref[2])
    note = "Ref.-Nr.: \(ref[1])"
  }
}

private struct EbaseTradePosition {
  let isin: String
  let shares: String
  let outgoing: Bool
  let gross: Decimal
  let currency: String
  let securityCurrency: String
  let fx: EbaseFX?

  init(_ text: String) throws {
    let fields = try ebaseMatch(text, "^(\(ebaseISIN)) (-?\(ebaseNumber)) \(ebaseNumber) ([A-Z]{3})(?: (\(ebaseNumber)))? \(ebaseMoney)$",
                                "Abrechnungsposition")
    isin = fields[1]
    shares = absolute(try importNumber(fields[2], locale: "de"))
    outgoing = fields[2].hasPrefix("-")
    gross = try ebaseDecimal(fields[5])
    currency = fields[6]
    securityCurrency = fields[3]
    if fields[4].isEmpty {
      guard securityCurrency == currency else { throw ebaseInvalid("Abrechnungskurs ohne Devisenkurs.") }
      fx = nil
    } else {
      fx = try EbaseFX(base: currency, term: securityCurrency, quote: fields[4])
    }
  }
}

func appendEbaseSecuritiesStatement(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  if regexFirst(text, "^Wiederanlage Ertragsaussch.ttung ", options: .anchorsMatchLines) != nil {
    try appendEbaseLegacyReinvestment(text, context: context, preview: &preview)
    return
  }
  let lines = text.components(separatedBy: "\n")
  let starts = lines.indices.compactMap { index -> (Int, EbaseBooking)? in
    let line = lines[index]
    guard let kind = EbaseBooking.patterns.first(where: { regexFirst(line, "^(?:\($0.rawValue)) .+$") != nil })
    else { return nil }
    return (index, kind)
  }
  let blocks = try starts.enumerated().map { index, start in
    let next = index + 1 == starts.count ? lines.endIndex : starts[index + 1].0
    return try EbaseBlock(kind: start.1, lines: lines[start.0..<next])
  }
  guard !blocks.isEmpty, blocks.count == regexMatches(text, ebaseReference, options: .anchorsMatchLines).count else {
    throw ebaseInvalid("Mindestens ein Buchungsblock fehlt oder ist unbekannt.")
  }

  for block in blocks where block.kind == .feeAssessment {
    let settlement = try ebaseSettlement(block.text)
    guard try ebaseDecimal(settlement[1]) == 0,
      regexFirst(block.text, #"(?m)^Die Belastung der offenen Forderung erfolgt in Depotposition "#) != nil
    else { throw ebaseInvalid("Eine Entgeltermittlung enthält eine nicht zugeordnete Zahlung.") }
  }

  // PP bestimmt die Wertpapierwährung nach dem ersten Vorkommen im Dokument, auch bei Fondserträgen.
  var trades: [(EbaseBlock, EbaseTradePosition, Security)] = []
  for block in blocks {
    try Task.checkCancellation()
    if block.kind == .buy || block.kind == .sell {
      let position = try EbaseTradePosition(block.text)
      let security = try importSecurity(&preview, context, name: block.name, isin: position.isin,
                                        currency: position.securityCurrency)
      trades.append((block, position, security))
    } else if block.kind == .dividend {
      let position = try ebaseFundPosition(block.text)
      _ = try importSecurity(&preview, context, name: block.name, isin: position[1], currency: position[3])
    }
  }

  var fees: [(EbaseBlock, EbaseTradePosition, Security, Decimal, String)] = []
  for (block, position, security) in trades {
    let isSell = block.kind == .sell
    guard position.outgoing == isSell else { throw ebaseInvalid("Vorzeichen der Stückzahl passt nicht zur Buchungsart.") }
    guard security.currency == position.currency || position.fx != nil else {
      throw ebaseInvalid("Wertpapierwährung weicht ab, aber ein belegter Devisenkurs der Ausführung fehlt.")
    }
    let advanceSale = block.header.hasPrefix("Verkauf wegen Vorabpauschale ")
    let feeSale = block.header.hasPrefix("Entgelt Verkauf ") || block.header.hasPrefix("Entgeltbelastung Verkauf ")
    let settlement: [String]
    var feeTitle: String?
    if advanceSale {
      settlement = try ebaseMatch(block.text, "^abzgl\\. Steuereinbehalt \(ebaseMoney)$", "Steuereinbehalt")
    } else if feeSale {
      let labels = #"(Depotf.hrungsentgelt|VL-Vertragsentgelt)"#
      let title = try ebaseMatch(block.text, "^\(labels) inkl\\. .*$", "Entgeltart")[1]
      settlement = block.header.hasPrefix("Entgeltbelastung ")
        ? try ebaseMatch(block.text, "^Summe \(ebaseMoney)$", "Entgeltsumme")
        : try ebaseMatch(block.text, "^\(title) inkl\\. .* \(ebaseMoney)$", "Entgeltsumme")
      feeTitle = title
    } else {
      settlement = try ebaseSettlement(block.text)
    }
    guard settlement[2] == position.currency else { throw ebaseInvalid("Abweichende Abrechnungswährung.") }
    let net = try ebaseDecimal(settlement[1])
    if let feeTitle { fees.append((block, position, security, net, feeTitle)) }
    var units = try ebaseUnits(block.text, currency: position.currency, fx: position.fx)
    let reconstructed = isSell ? net + ebaseCosts(units) : net - ebaseCosts(units)
    // PP-Originalbelege enthalten einzelne Abweichungen zwischen Kurswert und Netto plus Einheiten.
    // Die explizit ausgewiesenen Werte bleiben erhalten und die Differenz erscheint im Import.
    if reconstructed != position.gross {
      preview.warnings.append("Kurswert und Zahlungsbetrag weichen bei \(block.note) um ausgewiesene Abzüge ab.")
    }
    if let fx = position.fx,
       let gross = try fx.gross(position.gross, foreign: fx.convert(position.gross, from: fx.base),
                                security: security, account: position.currency) {
      units.insert(gross, at: 0)
    }
    let suffix: String?
    if block.header.hasPrefix("Entgelt Verkauf ") { suffix = "Entgelt Verkauf" }
    else if block.header.hasPrefix("Entgeltbelastung Verkauf ") { suffix = "Entgeltbelastung Verkauf" }
    else if regexFirst(block.text, "^vermögenswirksame Leistungen$", options: .anchorsMatchLines) != nil {
      suffix = "vermögenswirksame Leistungen"
    } else if advanceSale { suffix = "Verkauf wegen Vorabpauschale" }
    else if block.header.hasPrefix("Wiederanlage Fondsertrag ") { suffix = "Wiederanlage Fondsertrag" }
    else { suffix = nil }
    try appendImportTransaction(&preview, ebaseContext(context, position.currency), type: isSell ? "SELL" : "BUY",
      date: block.date, amount: decimalString(net), currency: position.currency, shares: position.shares,
      securityID: security.id, units: units, note: [block.note, suffix].compactMap { $0 }.joined(separator: " | "))
  }
  for block in blocks where block.kind == .dividend {
    try appendEbaseFundDividend(block, context: context, preview: &preview)
  }
  for block in blocks where block.kind == .advanceTax {
    try appendEbaseAdvanceTax(block, context: context, preview: &preview)
  }
  for block in blocks where block.kind == .inbound || block.kind == .outbound {
    try appendEbaseDelivery(block, context: context, preview: &preview)
  }
  for (block, position, security, amount, title) in fees {
    let gross = try position.fx.flatMap { fx in
      try fx.gross(position.gross, foreign: fx.convert(position.gross, from: fx.base),
                   security: security, account: position.currency)
    }
    try appendImportTransaction(&preview, ebaseContext(context, position.currency), type: "FEES", date: block.date,
      amount: decimalString(amount), currency: position.currency, shares: position.shares, securityID: security.id,
      units: gross.map { [$0] } ?? [], note: block.note + " | " + title)
  }
}

private func ebaseFundPosition(_ text: String) throws -> [String] {
  try ebaseMatch(text, "^(\(ebaseISIN)) (\(ebaseNumber)) \(ebaseNumber) ([A-Z]{3}) \(ebaseMoney)$", "Fondsertrag")
}

private func appendEbaseFundDividend(_ block: EbaseBlock, context: ImportContext,
                                      preview: inout ImportPreview) throws {
  let position = try ebaseFundPosition(block.text)
  let settlement = try ebaseSettlement(block.text, allowConversion: true)
  let tax = try ebaseTaxTable(block.text)
  let foreignGross = try ebaseDecimal(position[4])
  let currency = settlement[2]
  let net = try ebaseDecimal(settlement[1])
  guard position[3] == position[5] else { throw ebaseInvalid("Abweichende Ertragswährungen.") }
  let security = try importSecurity(&preview, context, name: block.name, isin: position[1], currency: position[3])
  let fx: EbaseFX?
  let converted = regexFirst(block.text,
    "^Zahlungsbetrag nach Währungskonvertierung mit Devisenkurs (\(ebaseNumber))(?: ([A-Z]{3})/([A-Z]{3}))? \(ebaseMoney)$",
    options: .anchorsMatchLines)
  if let converted {
    guard (converted[2].isEmpty || converted[2] == currency),
          (converted[3].isEmpty || converted[3] == position[5]), converted[5] == currency
    else { throw ebaseInvalid("Abweichendes Währungspaar beim Fondsertrag.") }
    fx = try EbaseFX(base: currency, term: position[5], quote: converted[1])
  } else if let tax, !tax[7].isEmpty {
    fx = try EbaseFX(base: tax[2], term: tax[9], quote: tax[7])
  } else { fx = nil }
  var units = try ebaseUnits(block.text, currency: currency, fx: fx)
  if let fx, currency != position[5],
     let unit = try fx.gross(net + ebaseCosts(units), foreign: foreignGross, security: security, account: currency) {
    units.insert(unit, at: 0)
  }
  let shares = try importNumber(position[2], locale: "de")
  try appendImportTransaction(&preview, ebaseContext(context, currency), type: "DIVIDENDS", date: block.date,
    amount: decimalString(net), currency: currency, shares: shares, securityID: security.id, units: units,
    note: block.note)
  let redundant = ImportSkippedItem(reason: "Fondsertrag als Dividende erfasst", date: block.date,
    amount: decimalString(net), currency: currency, shares: shares, isin: position[1])
  preview.skippedItems = (preview.skippedItems ?? []) + [redundant]
}

private func appendEbaseAdvanceTax(_ block: EbaseBlock, context: ImportContext,
                                   preview: inout ImportPreview) throws {
  let position = try ebaseMatch(block.text, "^(\(ebaseISIN)) -?\(ebaseNumber) ([A-Z]{3})$",
                                 "Wertpapier der Vorabpauschale")
  let date = try ebaseMatch(block.header, "^(Vorabpauschale zum Stichtag \(ebaseDate)) .*$",
                            "Stichtag der Vorabpauschale")[1]
  let settlement: [String]
  if let withholding = regexFirst(block.text, "^Belastung der angefallenen Steuern in Höhe von \(ebaseMoney).*$",
                                   options: .anchorsMatchLines) {
    settlement = withholding
  } else {
    settlement = try ebaseSettlement(block.text)
  }
  let currency = settlement[2]
  let tax = try ebaseMatch(block.text, "^Kapitalertragsteuer Solidaritätszuschlag Kirchensteuer$\\n\(ebaseMoney) \(ebaseMoney) \(ebaseMoney)$",
                            "Steuertabelle der Vorabpauschale")
  guard [tax[2], tax[4], tax[6]].allSatisfy({ $0 == currency }) else {
    throw ebaseInvalid("Abweichende Währung der Vorabpauschale.")
  }
  let amount = try ebaseDecimal(settlement[1])
  let listedTaxes = try [tax[1], tax[3], tax[5]].reduce(Decimal.zero) { try $0 + ebaseDecimal($1) }
  guard amount == listedTaxes else { throw ebaseInvalid("Steuerabzüge erklären die Vorabpauschale nicht.") }
  let security = try importSecurity(&preview, context, name: block.name, isin: position[1], currency: position[2])
  try appendImportTransaction(&preview, ebaseContext(context, currency), type: "TAXES", date: block.date,
    amount: decimalString(amount), currency: currency, securityID: security.id, note: block.note + " | " + date)
}

private func appendEbaseDelivery(_ block: EbaseBlock, context: ImportContext, preview: inout ImportPreview) throws {
  guard block.kind == .inbound else {
    throw ebaseInvalid("Ausgang mit Anteilverkauf und Entgelten benötigt eine eigene Regel.")
  }
  let position = try ebaseMatch(block.text, "^(\(ebaseISIN)) (\(ebaseNumber))$", "Lieferposition")
  let value = try ebaseMatch(block.text, "^Gegenwert der Anteile: \(ebaseMoney)$", "Einlieferungswert")
  let security = try importSecurity(&preview, context, name: block.name, isin: position[1], currency: value[2])
  try appendImportTransaction(&preview, context, type: "DELIVERY_INBOUND", date: block.date,
    amount: decimalString(ebaseDecimal(value[1])), currency: value[2],
    shares: importNumber(position[2], locale: "de"), securityID: security.id, note: block.note)
}

private func appendEbaseLegacyReinvestment(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  guard regexFirst(text, ebaseReference, options: .anchorsMatchLines) == nil else {
    throw ebaseInvalid("Gemischte ältere und aktuelle Abrechnungen.")
  }
  let securityRow = try ebaseMatch(text, "^\\d+\\.\\d+ (.+) \\(ISIN (\(ebaseISIN))\\)$", "Alte Depotposition")
  let order = try ebaseMatch(text, "^(Wiederanlage Ertragsaussch.ttung) \\S+ (\(ebaseDate)) \(ebaseNumber) (\(ebaseNumber)) \(ebaseMoney)$",
                             "Alte Wiederanlage")
  let security = try importSecurity(&preview, context, name: securityRow[1], isin: securityRow[2], currency: order[5])
  try appendImportTransaction(&preview, ebaseContext(context, order[5]), type: "BUY", date: importDate(order[2]),
    amount: decimalString(ebaseDecimal(order[4])), currency: order[5],
    shares: importNumber(order[3], locale: "de"), securityID: security.id, note: order[1])
}
