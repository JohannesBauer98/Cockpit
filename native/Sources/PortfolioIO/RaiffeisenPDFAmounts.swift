// SPDX-License-Identifier: EPL-1.0
// Betrags- und Währungsregeln nach PP 0.90.0 RaiffeisenBankgruppePDFExtractor.
import Foundation
import PortfolioCore

struct RaiffeisenCash {
  let amount: String
  let currency: String
  let debit: Bool
  let date: String?
}

func raiffeisenCash(_ rows: RaiffeisenRows) throws -> RaiffeisenCash {
  var candidates: [RaiffeisenCash] = []
  for entry in rows.matches(
    #"^Zu (Lasten|Gunsten) IBAN .+? (-?)(\#(raiffeisenNumber)) ([A-Z]{3})$"#)
  {
    let debit = entry[1] == "Lasten"
    guard debit == (entry[2] == "-") else {
      throw PortfolioIOError.invalid(
        "Raiffeisen: Vorzeichen der Kontobuchung widerspricht der Bezeichnung")
    }
    candidates.append(
      RaiffeisenCash(
        amount: try raiffeisenAmount(entry[3]), currency: entry[4], debit: debit, date: nil))
  }
  for entry in rows.matches(#"^Ausmachender Betrag (-?)(\#(raiffeisenNumber))([-+]?) ([A-Z]{3})$"#)
  {
    guard entry[1].isEmpty || entry[3].isEmpty else {
      throw PortfolioIOError.invalid("Raiffeisen: mehrdeutiges Vorzeichen")
    }
    candidates.append(
      RaiffeisenCash(
        amount: try raiffeisenAmount(entry[2]), currency: entry[4],
        debit: entry[1] == "-" || entry[3] == "-", date: nil))
  }
  for entry in rows.matches(
    #"^(Belastung|Gutschrift) Valuta (.+) ([A-Z]{3}) (\#(raiffeisenNumber))$"#)
  {
    candidates.append(
      RaiffeisenCash(
        amount: try raiffeisenAmount(entry[4]), currency: entry[3], debit: entry[1] == "Belastung",
        date: entry[2]))
  }
  guard candidates.count == 1, let cash = candidates.first, ["EUR", "CHF"].contains(cash.currency),
    decimalValue(cash.amount) > 0
  else {
    throw PortfolioIOError.invalid("Raiffeisen: eindeutiger Nettobetrag in EUR oder CHF fehlt")
  }
  return cash
}

struct RaiffeisenGross {
  let amount: String
  let currency: String
}

func raiffeisenPrintedGross(_ rows: RaiffeisenRows, pattern: String, reversed: String) throws
  -> RaiffeisenGross
{
  let normal = rows.matches(pattern)
  let other = rows.matches(reversed)
  guard normal.count + other.count == 1 else {
    throw PortfolioIOError.invalid("Raiffeisen: eindeutiger Bruttobetrag fehlt")
  }
  if let entry = normal.first {
    return RaiffeisenGross(amount: try raiffeisenAmount(entry[1]), currency: entry[2])
  }
  return RaiffeisenGross(amount: try raiffeisenAmount(other[0][2]), currency: other[0][1])
}

func raiffeisenDividendGross(_ rows: RaiffeisenRows) throws -> RaiffeisenGross {
  let fx = rows.matches(
    #"^Dividendengutschrift (\#(raiffeisenNumber)) ([A-Z]{3}) \#(raiffeisenNumber)\+ [A-Z]{3}$"#)
  if let value = fx.first, fx.count == 1 {
    return RaiffeisenGross(amount: try raiffeisenAmount(value[1]), currency: value[2])
  }
  return try raiffeisenPrintedGross(
    rows,
    pattern:
      #"^(?:Bruttobetrag:|Bruttoertrag:|Dividendengutschrift(?: nach .+?)?) (\#(raiffeisenNumber))\+? ([A-Z]{3})$"#,
    reversed: #"^(?:Dividende|Ertrag) ([A-Z]{3}) (\#(raiffeisenNumber))$"#)
}

struct RaiffeisenFX {
  let base: String
  let foreign: String
  let rate: Decimal
  let inverse: String

  init(base: String, foreign: String, rate: String) throws {
    self.base = base
    self.foreign = foreign
    self.rate = decimalValue(try raiffeisenAmount(rate, precision: 10))
    guard self.rate >= Decimal(string: "0.000001")!, self.rate <= 1_000_000 else {
      throw PortfolioIOError.invalid(
        "Raiffeisen: Devisenkurs liegt außerhalb des belegten Bereichs")
    }
    let reciprocal = 1 / self.rate
    let down = rounded(reciprocal, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    inverse = decimalString(reciprocal - down <= half ? down : down + half * 2)
  }

  func convert(_ amount: String) throws -> String {
    let exact = decimalValue(amount) * 100 / rate
    guard exact >= 0, exact <= 100_000_000_000_000 else {
      throw PortfolioIOError.invalid(
        "Raiffeisen: Fremdwährungsbetrag liegt außerhalb des belegten Bereichs")
    }
    if exact == 0 { return "0" }
    var normalized = exact
    var exponent = 0
    while normalized >= 10 {
      normalized /= 10
      exponent += 1
    }
    while normalized < 1 {
      normalized *= 10
      exponent -= 1
    }
    return decimalString(rounded(rounded(exact, scale: 9 - exponent), scale: 0) / 100)
  }

  func gross(_ amount: String, foreignAmount: String) -> TransactionUnit {
    TransactionUnit(
      type: "GROSS_VALUE", amount: amount, currency: base, forexAmount: foreignAmount,
      forexCurrency: foreign, exchangeRate: inverse)
  }
}

func raiffeisenRate(_ rows: RaiffeisenRows, base: String, foreign: String) throws -> RaiffeisenFX? {
  guard base != foreign else { return nil }
  if let rate = rows.matches(#"^Devisenkurs ([A-Z]{3}) / ([A-Z]{3}) (\#(raiffeisenNumber))$"#)
    .first,
    rate[1] == base, rate[2] == foreign
  {
    return try RaiffeisenFX(base: base, foreign: foreign, rate: rate[3])
  }
  let rate = try rows.one(
    #"^Devisenkurs: (\#(raiffeisenNumber)) \(\#(raiffeisenDayPattern)\) -?\#(raiffeisenNumber) ([A-Z]{3})$"#,
    "Devisenkurs")
  guard rate[2] == base else {
    throw PortfolioIOError.invalid("Raiffeisen: Kurswährung widerspricht der Kontowährung")
  }
  return try RaiffeisenFX(base: base, foreign: foreign, rate: rate[1])
}

func raiffeisenCosts(_ rows: RaiffeisenRows, currency: String, fx: RaiffeisenFX?) throws
  -> [TransactionUnit]
{
  let amount = raiffeisenNumber
  let suffix = " (" + amount + #")- ([A-Z]{3})$"#
  let minus = " -(" + amount + #") ([A-Z]{3})$"#
  let taxPatterns: [(String, Bool)] = [
    (#"^Kapitalertrags?steuer .+"# + suffix, false),
    (#"^Solidaritätszuschlag .+"# + suffix, false),
    (#"^Kirchensteuer .+"# + suffix, false),
    (#"^Quellensteuer:"# + minus, false),
    (#"^Auslands-KESt:"# + minus, false),
    (#"^KESt ausländische Dividende:"# + minus, false),
    (#"^KESt:"# + minus, false),
    (#"^Umsatzsteuer:"# + minus, false),
    (#"^Kursgewinn-KESt:"# + minus, false),
    (#"^Verrechnungssteuer .+ ([A-Z]{3}) -(\#(amount))$"#, true),
    (#"^Umsatzabgabe ([A-Z]{3}) -(\#(amount))$"#, true),
  ]
  let feePatterns: [(String, Bool)] = [
    (#"^Serviceentgelt:"# + minus, false),
    (#"^Provision .+"# + suffix, false),
    (#"^Provision"# + suffix, false),
    (#"^Eigene Spesen"# + suffix, false),
    (#"^Übertragungs-/Liefergebühr"# + suffix, false),
    (#"^Handelsortentgelt inkl\. Fremdspesen:"# + minus, false),
    (#"^Gebühren:"# + minus, false),
    (#"^Orderleitgebühr:"# + minus, false),
    (#"^Inkassogebühr:"# + minus, false),
    (#"^Zahlungsverkehr-Transaktionsgebühr:"# + minus, false),
    (#"^Börsengebühr ([A-Z]{3}) -(\#(amount))$"#, true),
    (#"^Transaktionsservice Grundpreis:"# + minus, false),
    (#"^Transaktionsservice variabel:"# + minus, false),
    (#"^Courtage ([A-Z]{3}) -(\#(amount))$"#, true),
    (#"^Devisenkomm/Courtage:"# + minus, false),
  ]
  var result: [TransactionUnit] = []
  func append(_ type: String, _ pattern: String, reversed: Bool = false) throws {
    // Die Umsatzsteuer erscheint zusätzlich in der Erläuterung der Bemessungsgrundlage.
    let indexes = rows.lines.indices.filter { regexFirst(rows.lines[$0], pattern) != nil }
    var matches = indexes.compactMap { regexFirst(rows.lines[$0], pattern) }
    if indexes.count == 2, let first = indexes.first, let last = indexes.last,
      rows.lines[first].hasPrefix("Umsatzsteuer:"),
      rows.lines[last] == rows.lines[first],
      rows.lines[last - 1].hasPrefix("Bemessungsgrundlage USt:")
    {
      matches.removeLast()
    }
    guard matches.count <= 1 else {
      throw PortfolioIOError.invalid("Raiffeisen: Kostenposition ist mehrdeutig")
    }
    guard let item = matches.first else { return }
    let value = try raiffeisenAmount(item[reversed ? 2 : 1])
    let code = item[reversed ? 1 : 2]
    if code == currency {
      result.append(TransactionUnit(type: type, amount: value, currency: currency))
    } else if let fx, fx.base == currency, fx.foreign == code {
      result.append(
        TransactionUnit(
          type: type, amount: try fx.convert(value), currency: currency, forexAmount: value,
          forexCurrency: code, exchangeRate: fx.inverse))
    } else {
      throw PortfolioIOError.invalid("Raiffeisen: Kosten in nicht zugeordneter Fremdwährung")
    }
  }
  for (pattern, reversed) in taxPatterns { try append("TAX", pattern, reversed: reversed) }
  if rows.has(#"^Einbehaltene Quellensteuer "#) {
    try append("TAX", #"^Einbehaltene Quellensteuer .+"# + suffix)
  } else {
    try append("TAX", #"^Anrechenbare Quellensteuer .+ (\#(amount)) ([A-Z]{3})$"#)
  }
  for (pattern, reversed) in feePatterns { try append("FEE", pattern, reversed: reversed) }
  return result
}

func raiffeisenReconcile(
  cash: RaiffeisenCash, gross: RaiffeisenGross, costs: [TransactionUnit], fx: RaiffeisenFX?,
  bought: Bool
) throws -> [TransactionUnit] {
  let charges = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let expected = decimalValue(cash.amount) + (bought ? -charges : charges)
  guard expected > 0 else {
    throw PortfolioIOError.invalid("Raiffeisen: Kosten übersteigen den Betrag")
  }
  if let fx, fx.foreign == gross.currency,
    abs(decimalValue(try fx.convert(gross.amount)) - expected) <= Decimal(string: "0.01")!
  {
    return [fx.gross(decimalString(expected), foreignAmount: gross.amount)] + costs
  }
  guard fx == nil, gross.currency == cash.currency, decimalValue(gross.amount) == expected else {
    throw PortfolioIOError.invalid("Raiffeisen: Brutto, Kosten und Netto widersprechen sich")
  }
  return costs
}
