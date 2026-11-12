import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Trade and income statements based on RaiffeisenBankgruppePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let raiffeisenDayPattern = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let raiffeisenNumber = #"[0-9.,'’]+"#
private let raiffeisenSource = "Raiffeisenbank Bankgruppe"

func isRaiffeisenDocument(_ raw: String) -> Bool {
  let issuer =
    #"Raiffeisen(?:bank|landesbank)|Freisinger Bank eG|Postfach 3069\s*·\s*55020 Mainz|^[ \t]*(?:VR Bank|RB )"#
  let layout =
    #"^[ \t]*(?:Geschäftsart:|Wertpapier Abrechnung|Börse - |Dividendengutschrift|Ertragsgutschrift|Kapitaltransaktion|Gebührenbelastung Depot|(?:.* )?Kontoauszug Nr\.|Auszug\s+[0-9]+/)"#
  return regexFirst(raw, issuer, options: .anchorsMatchLines) != nil
    && regexFirst(raw, layout, options: .anchorsMatchLines) != nil
}

func parseRaiffeisenPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: raiffeisenSource)
  do {
    guard isRaiffeisenDocument(raw) else {
      throw PortfolioIOError.invalid("Raiffeisen: Absender oder Abrechnungsformat fehlt")
    }
    let rows = RaiffeisenRows(raw)
    if rows.has(
      #"^(?:Geschäftsart:|Wertpapier Abrechnung) (?:Kauf|Verkauf|Rücknahme Fonds|Ausgabe Fonds)(?: |$)|^Börse - (?:Kauf|Zeichnung)$"#
    ) {
      try raiffeisenTrade(rows, context: context, result: &result)
    } else if rows.has(
      #"^Geschäftsart: Ertrag$|^Dividendengutschrift$|^Ertragsgutschrift nach |^Kapitaltransaktion - Ertrag$"#
    ) {
      try raiffeisenIncome(rows, context: context, result: &result)
    } else if rows.has(#"^Gebührenbelastung Depot$"#) {
      try raiffeisenDepotFee(rows, context: context, result: &result)
    } else if rows.has(#"^(?:.+ )?Kontoauszug Nr\. "#) {
      try raiffeisenAccountStatement(rows, context: context, result: &result)
    } else if rows.has(#"^Auszug [0-9]+/[0-9]+ vom "#)
      && rows.has(#"^Datum Buchungstext .* Betrag EUR$"#)
    {
      try raiffeisenDepotStatement(rows, context: context, result: &result)
    } else {
      throw PortfolioIOError.invalid(
        "Raiffeisen: Kontoauszug, Kapitalmaßnahme oder Storno braucht eine eigene Zuordnung")
    }
    return result
  } catch {
    var failed = ImportPreview(source: raiffeisenSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct RaiffeisenRows {
  let original: [String]
  let lines: [String]

  init(_ raw: String) {
    original = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    lines = original.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
  }

  func matches(_ pattern: String) -> [[String]] { lines.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    let matches = matches(pattern)
    guard matches.count == 1 else {
      throw PortfolioIOError.invalid("Raiffeisen: \(label) fehlt oder ist mehrdeutig")
    }
    return matches[0]
  }
}

func raiffeisenAmount(_ raw: String, precision: Int = 2, forceGerman: Bool = false) throws -> String
{
  let number = raw.replacingOccurrences(of: "’", with: "'")
  let locale: String
  if forceGerman
    || (number.lastIndex(of: ",").map { comma in
      number.lastIndex(of: ".").map { comma > $0 } ?? true
    } ?? false)
    || number.filter({ $0 == "." }).count > 1
  {
    locale = "de"
  } else {
    locale = "en"
  }
  return try importNumber(number, locale: locale, precision: precision)
}

private struct RaiffeisenSecurityPosition {
  let isin: String
  let name: String
  let currency: String
  let wkn: String?
  let shares: String

  init(_ rows: RaiffeisenRows, trade: Bool) throws {
    let normal = rows.original.indices.filter { rows.original[$0].hasPrefix("Titel: ") }
    let other = rows.original.indices.filter {
      regexFirst(rows.original[$0], #"^Stück \#(raiffeisenNumber) .+ \([A-Z0-9]{6}\)$"#) != nil
    }
    if normal.count == 1, other.isEmpty, let title = normal.first, title + 1 < rows.original.count,
      let fields = regexFirst(rows.original[title], #"^Titel: ([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+)$"#)
    {
      isin = fields[1]
      wkn = nil
      let next = rows.original[title + 1]
      let suffix = next.replacingOccurrences(
        of: #" - Ausschüttung$"#, with: "", options: .regularExpression)
      name = fields[2] + " " + suffix
      if trade {
        currency = try rows.one(#"^Kurs: \#(raiffeisenNumber) ([A-Z]{3})$"#, "Wertpapierwährung")[1]
        shares = try raiffeisenAmount(
          rows.one(#"^(?:Zugang|Abgang): (\#(raiffeisenNumber)) Stk(?: |$)"#, "Stückzahl")[1],
          precision: 8, forceGerman: true)
      } else {
        let description = rows.lines[title...].prefix {
          regexFirst($0, #"^(?:Verwahrart|Positionsdaten|Bruttobetrag|Bruttoertrag):"#) == nil
        }
        let currencies = description.compactMap {
          regexFirst($0, #"^(?:Dividende|Ertrag): \#(raiffeisenNumber) ([A-Z]{3})$"#)
        }
        guard currencies.count == 1 else {
          throw PortfolioIOError.invalid("Raiffeisen: Wertpapierwährung fehlt oder ist mehrdeutig")
        }
        currency = currencies[0][1]
        shares = try raiffeisenAmount(
          rows.one(#"^(\#(raiffeisenNumber)) Stk(?: |$)"#, "Stückzahl")[1],
          precision: 8, forceGerman: true)
      }
    } else if normal.isEmpty, other.count == 1, let position = other.first,
      position + 1 < rows.original.count,
      let fields = regexFirst(
        rows.original[position],
        #"^Stück\s+(\#(raiffeisenNumber))\s+(.+?)\s+([A-Z]{2}[A-Z0-9]{9}[0-9])\s+\(([A-Z0-9]{6})\)$"#
      )
    {
      isin = fields[3]
      wkn = fields[4]
      let next = rows.original[position + 1]
      name =
        next.hasPrefix("Handels-/Ausführungsplatz") || next.hasPrefix("Zahlbarkeitstag")
        ? fields[2] : fields[2] + " " + next
      currency =
        try trade
        ? rows.one(
          #"^Ausführungskurs \#(raiffeisenNumber) ([A-Z]{3})(?: |$)"#, "Wertpapierwährung")[1]
        : rows.one(
          #"^Zahlbarkeitstag \#(raiffeisenDayPattern) (?:Dividende|Ertrag) .+ \#(raiffeisenNumber) ([A-Z]{3})$"#,
          "Wertpapierwährung")[1]
      shares = try raiffeisenAmount(fields[1], precision: 8, forceGerman: true)
    } else if normal.isEmpty && other.isEmpty {
      let positions = rows.lines.indices.filter {
        trade
          ? rows.lines[$0].hasPrefix("Wir haben für Sie am ") : rows.lines[$0] == "Depotposition"
      }
      guard positions.count == 1, let position = positions.first, position + 2 < rows.lines.count,
        let fields = regexFirst(rows.lines[position + 1], #"^(\#(raiffeisenNumber)) (.+)$"#),
        let ids = regexFirst(
          rows.lines[position + 2],
          #"^Valoren-Nr\.: ([A-Z0-9]{5,9}), ISIN(?:-Nr\.:)? ([A-Z]{2}[A-Z0-9]{9}[0-9])(?: |$)"#)
      else { throw PortfolioIOError.invalid("Raiffeisen: Schweizer Wertpapierposition fehlt") }
      name = fields[2]
      isin = ids[2]
      wkn = ids[1]
      currency =
        try trade
        ? rows.one(#"^Kurs ([A-Z]{3}) \#(raiffeisenNumber)$"#, "Wertpapierwährung")[1]
        : rows.one(
          #"^(?:Dividende|Ertrag) ([A-Z]{3}) \#(raiffeisenNumber) pro Titel$"#, "Wertpapierwährung")[
            1]
      shares = try raiffeisenAmount(fields[1], precision: 8)
    } else {
      throw PortfolioIOError.invalid("Raiffeisen: mehrere Wertpapierpositionen")
    }
    guard decimalValue(shares) > 0 else {
      throw PortfolioIOError.invalid("Raiffeisen: Stückzahl muss positiv sein")
    }
  }

  func security(_ result: inout ImportPreview, _ context: ImportContext) throws -> Security {
    let count = result.securities.count
    var item = try importSecurity(
      &result, context, name: name, isin: isin, wkn: wkn?.count == 6 ? wkn : nil, currency: currency
    )
    if result.securities.count > count, let wkn {
      item.wkn = wkn
      result.securities[count] = item
    }
    guard item.currency == currency, item.isin == nil || item.isin == isin,
      item.wkn == nil || wkn == nil || item.wkn == wkn
    else {
      throw PortfolioIOError.invalid("Raiffeisen: Wertpapierkennung oder Währung widersprüchlich")
    }
    return item
  }
}

private func raiffeisenTrade(
  _ rows: RaiffeisenRows, context: ImportContext, result: inout ImportPreview
) throws {
  let direction = try rows.one(
    #"^(?:(?:Geschäftsart:|Wertpapier Abrechnung) (Kauf|Verkauf|Rücknahme Fonds|Ausgabe Fonds)(?: |$)|Börse - (Kauf|Zeichnung)$)"#,
    "Handelsrichtung")
  let bought = !["Verkauf", "Rücknahme Fonds"].contains(direction[1])
  let position = try RaiffeisenSecurityPosition(rows, trade: true)
  let dateRows = rows.matches(
    #"^(?:Handelszeit:|Schlusstag/-Zeit) (\#(raiffeisenDayPattern))(?: ([0-9]{2}:[0-9]{2}:[0-9]{2}))?(?: |$)"#
  )
  let date: String
  if let first = dateRows.first {
    guard dateRows.allSatisfy({ $0[1] == first[1] }) else {
      throw PortfolioIOError.invalid("Raiffeisen: Handelszeit an unterschiedlichen Tagen")
    }
    date = try importDate(first[1] + (first[2].isEmpty ? "" : " " + first[2]))
  } else {
    date = try importDate(
      rows.one(#"^Wir haben für Sie am (\#(raiffeisenDayPattern)) "#, "Handelstag")[1])
  }
  let cash = try raiffeisenCash(rows)
  guard cash.debit == bought else {
    throw PortfolioIOError.invalid("Raiffeisen: Kontobewegung widerspricht der Handelsrichtung")
  }
  let gross = try raiffeisenPrintedGross(
    rows, pattern: #"^Kurswert:? (?:-)?(\#(raiffeisenNumber))[-+]? ([A-Z]{3})$"#,
    reversed: #"^Kurswert ([A-Z]{3}) -?(\#(raiffeisenNumber))$"#)
  let fx = try raiffeisenRate(rows, base: cash.currency, foreign: position.currency)
  let costs = try raiffeisenCosts(rows, currency: cash.currency, fx: fx)
  let units = try raiffeisenReconcile(
    cash: cash, gross: gross, costs: costs, fx: fx, bought: bought)
  let security = try position.security(&result, context)
  try appendImportTransaction(
    &result, context, type: bought ? "BUY" : "SELL", date: date, amount: cash.amount,
    currency: cash.currency, shares: position.shares, securityID: security.id, units: units,
    note: raiffeisenNote(rows, trade: true))
}

private func raiffeisenIncome(
  _ rows: RaiffeisenRows, context: ImportContext, result: inout ImportPreview
) throws {
  let position = try RaiffeisenSecurityPosition(rows, trade: false)
  let cash = try raiffeisenCash(rows)
  let date: String
  if let value = cash.date {
    date = try raiffeisenDate(value)
  } else {
    date = try importDate(
      rows.one(
        #"^(?:Valuta |Den Betrag buchen wir mit Wertstellung )(\#(raiffeisenDayPattern))(?: |$)"#,
        "Ertragsvaluta")[1])
  }
  let fx = try raiffeisenRate(rows, base: cash.currency, foreign: position.currency)
  let costs = try raiffeisenCosts(rows, currency: cash.currency, fx: fx)
  let note = raiffeisenNote(rows, trade: false)
  let security = try position.security(&result, context)
  if cash.debit {
    guard rows.has(#"^Belastung KESt bei ausschüttungsgleichen Erträgen "#),
      costs.allSatisfy({ $0.type == "TAX" })
    else { throw PortfolioIOError.invalid("Raiffeisen: Ertragsbelastung ist nicht eindeutig") }
    let units: [TransactionUnit]
    if let fx {
      let foreign = try rows.one(#"^-(\#(raiffeisenNumber)) ([A-Z]{3})$"#, "Fremdwährungssteuer")
      let gross = try raiffeisenAmount(foreign[1])
      guard foreign[2] == fx.foreign,
        costs.compactMap(\.forexAmount).reduce(Decimal.zero, { $0 + decimalValue($1) })
          == decimalValue(gross),
        abs(decimalValue(try fx.convert(gross)) - decimalValue(cash.amount)) <= Decimal(
          string: "0.01")!
      else {
        throw PortfolioIOError.invalid("Raiffeisen: Fremdwährungssteuer widerspricht der Belastung")
      }
      units = [fx.gross(cash.amount, foreignAmount: gross)]
    } else {
      guard
        costs.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(cash.amount)
      else {
        throw PortfolioIOError.invalid("Raiffeisen: Steuersumme widerspricht der Belastung")
      }
      units = []
    }
    try appendImportTransaction(
      &result, context, type: "TAXES", date: date, amount: cash.amount, currency: cash.currency,
      shares: position.shares, securityID: security.id, units: units,
      note: [note, "Ausschüttungsgleicher Ertrag"].compactMap { $0 }.joined(separator: " | "))
    return
  }
  let gross = try raiffeisenDividendGross(rows)
  let units = try raiffeisenReconcile(cash: cash, gross: gross, costs: costs, fx: fx, bought: false)
  let exDates = rows.matches(
    #"^(?:Ex-Tag |Extag: |Ex-Datum )((?:\#(raiffeisenDayPattern))|(?:[0-9]{1,2}\. [A-Za-zäöüÄÖÜ]+ [0-9]{4}))(?: |$)"#
  )
  guard exDates.count <= 1 else {
    throw PortfolioIOError.invalid("Raiffeisen: Ex-Tag ist mehrdeutig")
  }
  try appendImportTransaction(
    &result, context, type: "DIVIDENDS", date: date, amount: cash.amount, currency: cash.currency,
    shares: position.shares, securityID: security.id, units: units, note: note)
  if let exDate = exDates.first {
    result.transactions[result.transactions.count - 1].exDate = try raiffeisenDate(exDate[1])
  }
}

private func raiffeisenDate(_ value: String) throws -> String {
  if regexFirst(value, #"^\#(raiffeisenDayPattern)$"#) != nil { return try importDate(value) }
  let parts = value.split(separator: " ")
  let months = [
    "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober",
    "November", "Dezember",
  ]
  guard parts.count == 3, let day = Int(parts[0].dropLast()),
    let month = months.firstIndex(of: String(parts[1]))
  else {
    throw PortfolioIOError.invalid("Raiffeisen: Datum ist ungültig")
  }
  return try importDate(String(parts[2]) + String(format: "-%02d-%02d", month + 1, day))
}

private func raiffeisenNote(_ rows: RaiffeisenRows, trade: Bool) -> String? {
  let reference = rows.matches(#"Referenz: ([0-9]+)"#).first.map { "Ref.-Nr.: " + $0[1] }
  let value: String?
  let extra: String?
  if trade {
    value =
      rows.matches(#"(Auftrags-Nr\.: [0-9]+)"#).first?[1]
      ?? rows.matches(#"(Dauerauftrag-Nr\.: [0-9]+)"#).first?[1]
      ?? rows.matches(#"^(Auftragsnummer .+)$"#).first?[1] ?? reference
    extra = rows.matches(#"^(Limit .+)$"#).first?[1]
  } else {
    let event = rows.matches(#"^([0-9]+) - \#(raiffeisenDayPattern)(?: |$)"#).first?[1]
    value =
      rows.matches(#"(Abrechnungsnr\. .+)$"#).first?[1] ?? reference
      ?? event.map { "Ref.-Nr.: " + $0 }
    extra = rows.matches(#" Art der Dividende (.+)$"#).first?[1]
  }
  let parts = [value, extra].compactMap { $0 }
  return parts.isEmpty ? nil : parts.joined(separator: " | ")
}
