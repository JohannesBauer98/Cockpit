import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let statementDividend = #"^(?:Dividende|Dividend|Fondsaussch.ttung|Dividendo|Dividenda)$"#
private let statementTax =
  #"^(?:Dividendensteuer|Dividend Tax|Dividendbelasting|Ritenuta sul dividendo|Imp.ts sur dividende|Retenci.n del dividendo)$"#
private let statementADR = #"^ADR/GDR Weitergabegeb.hr$"#
private let statementFX =
  #"^(?:W.hrungswechsel|FX (?:Credit|Debit|vyu.tov.n. konverze m.ny)|Op.ration de change - (?:Cr.dit|D.bit)|Valuta (?:Creditering|Debitering)|(?:Credito|Prelievo) FX|(?:Ingreso|Retirada) Cambio de Divisa)(?: |$)"#
private let statementDeposit =
  #"^(?:(?:SOFORT|iDEAL|flatex) )?(?:Einzahlung|D.p.t|Deposit|Deposito|Storting|Ingreso|Vklad)(?: flatex| iDEAL)?$"#
private let statementRemoval = #"^(?:Auszahlung|Prelievo flatex|(?:(?:flatex|iDEAL) )?terugstorting)$"#
private let statementInterest = #"^(?:Flatex )?(?:Zinsen|Interest|Interesse)(?: f.r Leerverkauf| Income)?$"#
private let statementMarketFees =
  #"^(?:Einrichtung von(?: Handelsmodalit.ten)?|DEGIRO Aansluitingskosten|Giro Exchange Connection Fee|DEGIRO Costi di connessione|DEGIRO poplatek za Obchodov.n.|Frais de connexion aux places boursi.res|Geb.hr f.r Kapitalma.nahme)"#
private let statementOptionFee = #"^Geb.hr für Aus.bung/Zuteilung$"#
private let statementRefund = #"^(?:Rabatt|Gutschrift|Remboursement) .+$"#

private struct DegiroStatementRow {
  let index: Int
  let day: String
  let time: String
  let valueDay: String?
  let name: String?
  let isin: String?
  let label: String
  let currency: String
  let amount: Decimal
  let rate: Decimal?

  var date: String { get throws { try degiroDate(day, time: time) } }
  var isDividend: Bool { regexFirst(label, statementDividend) != nil }
  var isTax: Bool { regexFirst(label, statementTax) != nil }
  var isADR: Bool { regexFirst(label, statementADR) != nil }

  init?(line: String, index: Int) throws {
    let money = #"-?[0-9][0-9.,'’ ]*?"#
    let pattern =
      "^(\(degiroDay)) ([0-9]{2}:[0-9]{2}) (?:(\(degiroDay)) )?"
      + "(.+?) ([A-Z]{3}) (\(money)) ([A-Z]{3}) (\(money))$"
    guard let fields = regexFirst(line, pattern) else { return nil }
    self.index = index
    self.day = fields[1]
    self.time = fields[2]
    self.valueDay = fields[3].isEmpty ? nil : fields[3]
    let security = regexFirst(fields[4], "^(.+) (\(degiroISIN)) (.+)$")
    self.name = security?[1]
    self.isin = security?[2]
    let description = security?[3] ?? fields[4]
    if regexFirst(description, statementFX) != nil,
      let quote = regexFirst(description, #"^(.*?) ([0-9][0-9.,'’]*)$"#)
    {
      self.label = quote[1]
      self.rate = try degiroNumber(quote[2])
    } else {
      self.label = description
      self.rate = nil
    }
    self.currency = fields[5]
    self.amount = try degiroNumber(fields[6])
    guard fields[7] == currency else {
      throw degiroInvalid("Betrag und Saldo haben unterschiedliche Währungen in Zeile \(index + 1).")
    }
  }

  func resolveSecurity(
    _ result: inout ImportPreview, _ context: ImportContext, optionalCurrency: Bool = false
  ) throws -> Security {
    guard let name, let isin else {
      throw degiroInvalid("Wertpapierkennung in Zeile \(index + 1) fehlt.")
    }
    if optionalCurrency {
      return try importSecurity(
        &result, context, name: name, isin: isin, currency: currency)
    }
    return try degiroSecurity(&result, context, name: name, isin: isin, currency: currency)
  }
}

private struct DegiroStatementExchange {
  let term: DegiroStatementRow
  let base: DegiroStatementRow
  let rate: Decimal

  func applies(to row: DegiroStatementRow, day: String) -> Bool {
    guard term.index < row.index, term.currency == row.currency else { return false }
    if let valueDay = term.valueDay ?? base.valueDay {
      return base.day == day || valueDay == day
    }
    return base.day == day || abs(term.amount) == abs(row.amount)
  }

  func convert(_ amount: Decimal) -> Decimal {
    rounded(degiroTenSignificantDigits(amount / rate))
  }

  func unit(_ type: String, amount: Decimal, foreign: Decimal) throws -> TransactionUnit {
    .init(
      type: type, amount: decimalString(amount), currency: base.currency,
      forexAmount: decimalString(foreign), forexCurrency: term.currency,
      exchangeRate: decimalString(
        type == "GROSS_VALUE" ? try degiroRateInverse(rate) : degiroTenSignificantDigits(1 / rate)))
  }
}

private func degiroTenSignificantDigits(_ value: Decimal) -> Decimal {
  guard value > 0 else { return value }
  let parts = decimalString(value).split(separator: ".", omittingEmptySubsequences: false)
  if parts[0] != "0" { return rounded(value, scale: 10 - parts[0].count) }
  let leadingZeros = parts.count == 2 ? parts[1].prefix(while: { $0 == "0" }).count : 0
  return rounded(value, scale: 10 + leadingZeros)
}

private func degiroStatementExchanges(_ rows: [DegiroStatementRow]) -> [DegiroStatementExchange] {
  zip(rows, rows.dropFirst()).compactMap { first, second in
    guard first.day == second.day, first.time == second.time, first.valueDay == second.valueDay,
      first.currency != second.currency, first.amount * second.amount < 0,
      regexFirst(first.label, statementFX) != nil, regexFirst(second.label, statementFX) != nil,
      let rate = second.rate, first.rate == nil, rate > 0
    else { return nil }
    if first.valueDay == nil {
      return .init(term: first, base: second, rate: rate)
    }
    return .init(term: second, base: first, rate: rate)
  }
}

private func degiroMarketFeeNote(
  _ label: String, index: Int, lines: [String]
) -> String {
  let continuations = lines.dropFirst(index + 1).prefix(2)
  if label == "Einrichtung von", continuations.count == 2,
    regexFirst(continuations.first ?? "", #"^Handelsmodalit.ten$"#) != nil,
    regexFirst(continuations.last ?? "", #"^[0-9]{4}$"#) != nil
  {
    return ([label] + continuations).joined(separator: " ")
  }
  if let next = continuations.first {
    if label.contains("("), !label.hasSuffix(")"),
      regexFirst(next, #"^[^0-9].*\)$"#) != nil
    {
      return label + " " + next
    }
    if let suffix = regexFirst(next, #"^([0-9]{4} \(.*\))"#) {
      let head = regexFirst(label, statementMarketFees)?[0] ?? label
      return head + " " + suffix[1]
    }
  }
  return label
}

func appendDegiroStatement(
  _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
  let lines = text.components(separatedBy: "\n")
  let candidates = try lines.enumerated().compactMap { index, line in
    try Task.checkCancellation()
    return try DegiroStatementRow(line: line, index: index)
  }
  let byLine = Dictionary(uniqueKeysWithValues: candidates.map { ($0.index, $0) })
  let exchanges = degiroStatementExchanges(candidates)
  let dividends = candidates.filter(\.isDividend)
  let taxes = candidates.filter(\.isTax)
  let adrs = candidates.filter(\.isADR)
  let currency = context.accountCurrency ?? context.baseCurrency
  var attachedTaxes = Set<Int>()
  var taxBelow: [Int: DegiroStatementRow] = [:]
  for (index, row) in dividends.enumerated() {
    let end = index + 1 < dividends.count ? dividends[index + 1].index : lines.count
    if let tax = taxes.first(where: { $0.index > row.index && $0.index < end && $0.amount < 0 }),
      tax.isin == row.isin
    {
      attachedTaxes.insert(tax.index)
      taxBelow[row.index] = tax
    }
  }
  var taxAbove: [Int: DegiroStatementRow] = [:]
  for row in dividends {
    if let tax = byLine[row.index - 1], tax.isTax, tax.amount < 0, tax.day == row.day,
      tax.isin == row.isin, !attachedTaxes.contains(tax.index)
    {
      attachedTaxes.insert(tax.index)
      taxAbove[row.index] = tax
    }
  }

  func append(
    _ row: DegiroStatementRow, type: String, amount: Decimal? = nil, targetCurrency: String? = nil,
    security: Security? = nil, units: [TransactionUnit] = [], note: String? = nil,
    into preview: inout ImportPreview
  ) throws {
    let target = targetCurrency ?? row.currency
    let total = amount ?? abs(row.amount)
    guard total > 0 else { return }
    guard target == currency || context.accountCurrency == nil else {
      throw degiroInvalid("Kontoauszug benötigt ein Verrechnungskonto in \(target).")
    }
    try appendImportTransaction(
      &preview, context, type: type, date: try row.date, amount: decimalString(total),
      currency: target, securityID: security?.id, units: units, note: note)
  }

  func exchange(for row: DegiroStatementRow, withValueDay: Bool) -> DegiroStatementExchange? {
    exchanges.last { $0.applies(to: row, day: row.day) }
      ?? (withValueDay ? row.valueDay.flatMap { valueDay in
        exchanges.last { $0.applies(to: row, day: valueDay) }
      } : nil)
  }

  for row in candidates where row.isin == nil && regexFirst(row.label, statementDeposit) != nil {
    guard row.amount >= 0 else { throw degiroInvalid("Einzahlung mit negativem Betrag.") }
    try append(row, type: "DEPOSIT", note: row.label, into: &result)
  }
  for row in candidates where row.isin == nil && regexFirst(row.label, statementRemoval) != nil {
    guard row.amount <= 0 else { throw degiroInvalid("Auszahlung mit positivem Betrag.") }
    try append(row, type: "REMOVAL", note: row.label, into: &result)
  }
  for row in dividends {
    guard row.amount >= 0 else {
      throw degiroInvalid("Dividendenstorno in Zeile \(row.index + 1) benötigt die ursprüngliche Buchung.")
    }
    let security = try row.resolveSecurity(&result, context)
    let fx = row.currency == currency ? nil : exchange(for: row, withValueDay: true)
    if row.currency != currency, fx == nil {
      throw degiroInvalid("Kein belegter Wechselkurs für Dividende in Zeile \(row.index + 1).")
    }
    let target = fx?.base.currency ?? row.currency
    let gross = fx?.convert(row.amount) ?? row.amount
    var amount = gross
    var units = try fx.map { [try $0.unit("GROSS_VALUE", amount: gross, foreign: row.amount)] } ?? []
    let dividendEnd = dividends.first(where: { $0.index > row.index })?.index ?? lines.count
    let fee = adrs.first(where: {
      $0.index > row.index && $0.index < dividendEnd && $0.amount < 0
    }).flatMap { $0.isin == row.isin ? $0 : nil }
    for (charge, type) in [(taxBelow[row.index], "TAX"), (taxAbove[row.index], "TAX"), (fee, "FEE")] {
      guard let charge else { continue }
      guard charge.currency == row.currency else {
        throw degiroInvalid("Dividendenabzug in abweichender Währung in Zeile \(charge.index + 1).")
      }
      let foreign = abs(charge.amount)
      let converted = fx?.convert(foreign) ?? foreign
      units.append(try fx?.unit(type, amount: converted, foreign: foreign)
        ?? .init(type: type, amount: decimalString(converted), currency: target))
      amount -= converted
    }
    if let fx, abs(amount - abs(fx.base.amount)) == Decimal(string: "0.01") {
      let delta = amount - abs(fx.base.amount)
      amount = abs(fx.base.amount)
      if let first = units.firstIndex(where: { $0.type != "GROSS_VALUE" }) {
        let candidate = units.remove(at: first)
        let adjusted = decimalValue(candidate.amount) + delta
        guard adjusted >= 0 else { throw degiroInvalid("Negativer gerundeter Dividendenabzug.") }
        let reciprocal = try degiroRateInverse(decimalValue(candidate.exchangeRate ?? "0"))
        let product = adjusted * reciprocal
        let floor = rounded(product, scale: 2, mode: .down)
        let roundedForeign = product - floor > Decimal(string: "0.005")! ? floor + Decimal(string: "0.01")! : floor
        var replacement = candidate
        replacement.amount = decimalString(adjusted)
        replacement.forexAmount = decimalString(roundedForeign)
        units.append(replacement)
      }
    }
    if let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }) {
      let adjustedGross = amount + units.filter { $0.type != "GROSS_VALUE" }
        .reduce(Decimal(0)) { $0 + decimalValue($1.amount) }
      units[index].amount = decimalString(adjustedGross)
    }
    guard amount >= 0 else { throw degiroInvalid("Dividendenabzüge übersteigen den Bruttobetrag.") }
    try append(row, type: "DIVIDENDS", amount: amount, targetCurrency: target,
      security: security, units: units, into: &result)
  }

  func standalone(
    _ row: DegiroStatementRow, type: String, note: String, into preview: inout ImportPreview
  ) throws {
    let security = try row.resolveSecurity(&preview, context, optionalCurrency: true)
    let amount = abs(row.amount)
    if row.currency == currency {
      try append(row, type: type, security: security, note: note, into: &preview)
    } else if let fx = exchange(for: row, withValueDay: false) {
      let converted = fx.convert(amount)
      try append(
        row, type: type, amount: converted, targetCurrency: fx.base.currency, security: security,
        units: [try fx.unit("GROSS_VALUE", amount: converted, foreign: amount)], note: note, into: &preview)
    } else {
      throw degiroInvalid("Kein belegter Wechselkurs für \(note) in Zeile \(row.index + 1).")
    }
  }
  for row in taxes where !attachedTaxes.contains(row.index) {
    try standalone(
      row, type: row.amount < 0 ? "TAXES" : "TAX_REFUND",
      note: row.label + ": " + (row.isin ?? ""), into: &result)
  }
  for row in candidates where row.isin == nil && regexFirst(row.label, statementInterest) != nil {
    try append(row, type: row.amount < 0 ? "INTEREST_CHARGE" : "INTEREST",
      note: row.label, into: &result)
  }
  for row in candidates where row.isin == nil && regexFirst(row.label, #"^SOFORT Zahlungsgeb.hr$"#) != nil {
    guard row.amount <= 0 else { throw degiroInvalid("Zahlungsgebühr mit positivem Betrag.") }
    try append(row, type: "FEES", note: row.label, into: &result)
  }
  for row in candidates {
    if regexFirst(row.label, statementMarketFees) != nil, row.isin == nil {
      try append(row, type: row.amount < 0 ? "FEES" : "FEES_REFUND",
        note: degiroMarketFeeNote(row.label, index: row.index, lines: lines), into: &result)
    } else if row.isADR, !dividends.contains(where: {
      $0.day == row.day && $0.time == row.time && $0.isin == row.isin
    }) {
      try standalone(row, type: row.amount < 0 ? "FEES" : "FEES_REFUND",
        note: (row.isin ?? "") + ": " + row.label, into: &result)
    }
  }
  for row in candidates where regexFirst(row.label, statementOptionFee) != nil {
    guard row.amount <= 0 else { throw degiroInvalid("Optionsgebühr mit positivem Betrag.") }
    let security = try row.resolveSecurity(&result, context, optionalCurrency: true)
    try append(row, type: "FEES", security: security, note: row.label, into: &result)
  }
  for row in candidates where row.isin == nil && regexFirst(row.label, statementRefund) != nil {
    guard row.amount >= 0 else { throw degiroInvalid("Gebührenerstattung mit negativem Betrag.") }
    try append(row, type: "FEES_REFUND", note: row.label, into: &result)
  }
  guard Set(result.transactions.map(\.currency)).count <= 1 else {
    throw degiroInvalid("Kontoauszug enthält Buchungen für mehrere Verrechnungskontowährungen.")
  }
  result.warnings.append(
    "DEGIRO-Kontoauszug: Die Vorschau enthält erkannte Kontobuchungen. Wertpapiergeschäfte benötigen die separate Transaktionsübersicht. Devisenzeilen dienen der Umrechnung. Geldkonto-Sweeps und weitere nicht unterstützte Zeilen werden ausgelassen. Gleiche die Vorschau mit dem Kontoauszug ab.")
}
