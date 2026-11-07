import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Derived from PP0.90.0 OnvistaPDFExtractor and ExtrExchangeRate.
import Foundation
import PortfolioCore

struct OnvistaFX {
  let base: String
  let foreign: String
  let rate: Decimal
  let inverse: String
  init(base: String, foreign: String, rate: String) throws {
    self.base = base
    self.foreign = foreign
    self.rate = decimalValue(try importNumber(rate, locale: "de", precision: 10))
    guard base != foreign, self.rate >= 0.000001, self.rate <= 1_000_000 else {
      throw PortfolioIOError.invalid("Onvista: ungültiger Wechselkurs")
    }
    let value = 1 / self.rate
    let lower = rounded(value, scale: 10, mode: .down)
    inverse = decimalString(
      value - lower <= Decimal(string: "0.00000000005")!
        ? lower : lower + Decimal(string: "0.0000000001")!)
  }
  func convert(_ amount: String, from currency: String) throws -> String {
    guard currency == base || currency == foreign else {
      throw PortfolioIOError.invalid("Onvista: fremde Kurswährung")
    }
    let value = decimalValue(amount) * 100 / (currency == foreign ? rate : 1 / rate)
    guard value >= 0, value <= 100_000_000_000_000 else {
      throw PortfolioIOError.invalid("Onvista: FX-Betragsgrenze")
    }
    if value == 0 { return "0" }
    var v = value
    var order = 0
    while v >= 10 {
      v /= 10
      order += 1
    }
    while v < 1 {
      v *= 10
      order -= 1
    }
    return decimalString(rounded(rounded(value, scale: 9 - order), scale: 0) / 100)
  }
  func unit(_ kind: String, _ amount: String, _ currency: String) throws -> TransactionUnit {
    if currency == base { return TransactionUnit(type: kind, amount: amount, currency: base) }
    return TransactionUnit(
      type: kind, amount: try convert(amount, from: currency), currency: base, forexAmount: amount,
      forexCurrency: foreign, exchangeRate: inverse)
  }
  func gross(_ amount: String, from currency: String) throws -> TransactionUnit {
    if currency == foreign { return try unit("GROSS_VALUE", amount, currency) }
    guard currency == base else {
      throw PortfolioIOError.invalid("Onvista: Bruttowährung widerspricht Wechselkurspaar")
    }
    return TransactionUnit(
      type: "GROSS_VALUE", amount: amount, currency: base,
      forexAmount: try convert(amount, from: base), forexCurrency: foreign, exchangeRate: inverse)
  }
}
func onvistaUnits(_ text: String, currency: String, fx: OnvistaFX?, fees: Bool = true) throws
  -> [TransactionUnit]
{
  var units: [TransactionUnit] = []
  let knownDebit =
    "(?:Kurswert|Orderprovision|Handelsplatzgeb.hr|B.rsengeb.hr|Maklercourtage|Geb.hren|Fremdspesen|Finanztrans\\. Steuer|Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer|St.ckzinsen|Ausmachender Betrag|Registrierungsgeb.hr|Dt\\. Umsatzsteuer) +[A-Z]{3} +[0-9.,]+-$"
  for row in onvistaMatchingRows(text, "^.*[A-Z]{3} +[0-9.,]+-$") {
    guard regexFirst(row[0], knownDebit) != nil else {
      throw PortfolioIOError.invalid("Onvista: unbekannte belastete Kostenzeile")
    }
  }

  for row in text.components(separatedBy: "\n") {
    if regexFirst(
      row,
      "(?:Orderprovision|Handelsplatzgeb.hr|B.rsengeb.hr|Maklercourtage|Geb.hren|Fremdspesen) +[A-Z]{3} "
    ) != nil {
      guard regexFirst(row, " [0-9.,]+-$") != nil else {
        throw PortfolioIOError.invalid("Onvista: ungültige Gebührenrichtung/Betrag")
      }
    }
    if regexFirst(row, "^einbehalten(?:e|er) .* [A-Z]{3} +[+-]") != nil {
      throw PortfolioIOError.invalid(
        "Onvista: negative einbehaltene Steuer benötigt gesonderte Erstattungsregel")
    }
  }
  let negative = text.contains("zu versteuern (negativ)") || text.contains("Ertragsthesaurierung ")
  let taxPatterns = [
    "^.*Finanztrans\\. Steuer", "^.*Kapitalertragsteuer", "^.*Solidarit.tszuschlag",
    "^.*Kirchensteuer", "^ausl.ndische Quellensteuer.*", "^.*anrechenbare US-Quellensteuer.*",
    "^anrechenbare Quellensteuer", "^einbehaltene Kapitalertrags(?:s)?teuer",
    "^einbehaltener Solidarit.tszuschlag", "^einbehaltene Kirchensteuer",
    "^einbehaltene Kirchensteuer Ehegatte/Lebenspartner",
  ]
  if !negative {
    for (index, pattern) in taxPatterns.enumerated() {
      let rows = onvistaMatchingRows(
        text, pattern + " +([A-Z]{3}) +([0-9.,]+)" + (index < 4 ? "-$" : ".*$"))
      guard rows.count <= 1 else {
        throw PortfolioIOError.invalid("Onvista: Steuerzeile mehrdeutig")
      }
      if let row = rows.first {
        let amount = try onvistaMoney(row[2])
        if decimalValue(amount) > 0 {
          units.append(try onvistaCostUnit("TAX", amount, row[1], currency, fx))
        }
      }
    }
  }
  if fees {
    for label in [
      "Orderprovision", "Handelsplatzgeb.hr", "B.rsengeb.hr", "Maklercourtage", "Geb.hren",
      "Fremdspesen",
    ] {
      let rows = onvistaMatchingRows(text, "^(?:.* )?" + label + " +([A-Z]{3}) +([0-9.,]+)-$")
      guard rows.count <= 1 else {
        throw PortfolioIOError.invalid("Onvista: Gebührenzeile mehrdeutig")
      }
      if let row = rows.first {
        let amount = try onvistaMoney(row[2])
        if decimalValue(amount) > 0 {
          units.append(try onvistaCostUnit("FEE", amount, row[1], currency, fx))
        }
      }
    }
  }
  return units
}
func onvistaCostUnit(
  _ kind: String, _ amount: String, _ code: String, _ currency: String, _ fx: OnvistaFX?
)
  throws -> TransactionUnit
{
  if code == currency { return TransactionUnit(type: kind, amount: amount, currency: currency) }
  guard let fx, fx.base == currency, fx.foreign == code else {
    throw PortfolioIOError.invalid("Onvista: Kostenwährung ohne passenden Kurs")
  }
  return try fx.unit(kind, amount, code)
}
func reconcileOnvistaGross(_ units: inout [TransactionUnit], net: String, buy: Bool) throws {
  let costs = units.filter { $0.type != "GROSS_VALUE" }.reduce(Decimal.zero) {
    $0 + decimalValue($1.amount)
  }
  let expected = decimalValue(net) + (buy ? -costs : costs)
  guard expected >= 0 else { throw PortfolioIOError.invalid("Onvista: Kosten übersteigen Brutto") }
  if let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }),
    decimalValue(units[index].amount) != expected
  {
    guard abs(decimalValue(units[index].amount) - expected) <= 0.01 else {
      throw PortfolioIOError.invalid("Onvista: gedrucktes Brutto widerspricht Netto/Kosten")
    }
    var gross = units.remove(at: index)
    gross.amount = decimalString(expected)
    units.append(gross)
  }
}
