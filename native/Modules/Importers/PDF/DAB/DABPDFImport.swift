import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Native interpretation of the public PP 0.90.0 DABPDFExtractor statement rules.
import Foundation
import PortfolioCore

func isDABDocument(_ text: String) -> Bool {
  let normalized = text.replacingOccurrences(of: "\u{feff}", with: "")
  let issuer =
    #"(?i)^[\t ]*(?:DAB Bank(?: AG)?(?:[\t ]*>.*|[\t ]+ist eine eingetragene Marke der BNP Paribas S\.A\. Niederlassung Deutschland.*)?|BNP Paribas S\.A\. Niederlassung Deutschland[\t ]*[>,].*Landsberger (?:Straße|Str\.) 300.*)[\t ]*$"#
  if dabFirst(normalized, issuer) != nil { return true }

  // Consors order statements also use the Wealth Management sender.
  let wealthIssuer =
    #"(?i)^[\t ]*BNP Paribas Wealth Management ist ein Gesch.ftsbereich der BNP Paribas S\.A\. Niederlassung Deutschland.*$"#
  return dabFirst(normalized, wealthIssuer) != nil
    && dabFirst(normalized, #"(?i)^[\t ]*(?:Dividenden|Ertr.gnis|Ertrags)gutschrift[\t ]*$"#) != nil
}

func parseDABPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let text = raw.replacingOccurrences(of: "\u{feff}", with: "")
    .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
    .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
  var result = ImportPreview(source: "DAB Bank / BNP Paribas S.A.")
  do {
    guard isDABDocument(text) else { throw dabInvalid("Absender fehlt.") }
    guard
      dabFirst(
        text,
        #"^(?:Postbank(?: AG)?|Deutsche Bank AG|N26 Bank (?:AG|SE)|ING-DiBa AG|Consorsbank|Trade Republic Bank GmbH|Commerzbank AG)$"#
      ) == nil
    else {
      throw dabInvalid("Gemischte Bankabsender benötigen getrennte Belege.")
    }
    guard dabFirst(text, #"^(?:Storno(?:abrechnung|beleg)?|Stornierung)(?: |$)"#) == nil else {
      throw dabInvalid("Storno benötigt eine eindeutige Originalzuordnung.")
    }
    if dabFirst(text, #"^(?:Verm.gensstatus|Verm.gensbericht|Kontoauszug)(?: |$)"#) != nil {
      try appendDABStatement(text, context: context, result: &result)
    } else if dabFirst(text, #"^(?:Kauf|(?:Spitze )?Verkauf|Gesamtf.lligkeit) "#) != nil {
      try appendDABTrades(text, context: context, result: &result)
    } else if dabFirst(text, #"^(?:Korrektur - Verkauf|Steuerausgleich |Steuerbelastung )"#) != nil
    {
      try appendDABTaxDocument(text, context: context, result: &result)
    } else if dabFirst(
      text, #"^(?:Dividendengutschrift|Ertr.gnisgutschrift|Ertragsgutschrift)(?: |$)"#) != nil
    {
      try appendDABIncome(text, context: context, result: &result)
    } else if dabFirst(
      text,
      #"^(?:Einbuchung|Ausbuchung|Split|Freie Lieferung|Umtausch/Bezug|Wertpapier.bertrag)(?: |$)"#)
      != nil
    {
      try appendDABDelivery(text, context: context, result: &result)
    } else {
      throw dabInvalid("Unbekannter Belegtyp.")
    }
    let currencies: Set<String> = ["CAD", "CHF", "EUR", "JPY", "USD", "ZAR"]
    guard
      result.transactions.allSatisfy({
        currencies.contains($0.currency)
          && $0.units.allSatisfy {
            currencies.contains($0.currency) && ($0.forexCurrency.map(currencies.contains) ?? true)
          }
      }),
      result.securities.allSatisfy({ currencies.contains($0.currency) }),
      (result.skippedItems ?? []).allSatisfy({ currencies.contains($0.currency) })
    else { throw dabInvalid("Währung außerhalb der originalgeprüften DAB-Teilmenge.") }
    guard !result.transactions.isEmpty || !(result.skippedItems ?? []).isEmpty else {
      throw dabInvalid("Keine belegte Buchung gefunden.")
    }
  } catch {
    result.securities = []
    result.transactions = []
    result.skippedItems = nil
    result.errors.append(error.localizedDescription)
  }
  return result
}

let dabDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let dabID = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let dabAmountPattern = #"[0-9.,]+"#

func dabInvalid(_ message: String) -> PortfolioIOError {
  .invalid("DAB: " + message)
}

func dabMatches(_ text: String, _ pattern: String) -> [[String]] {
  regexMatches(text, pattern, options: .anchorsMatchLines)
}

func dabFirst(_ text: String, _ pattern: String) -> [String]? {
  regexFirst(text, pattern, options: .anchorsMatchLines)
}

func dabOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let rows = dabMatches(text, pattern)
  guard rows.count == 1 else { throw dabInvalid("\(label) fehlt oder ist mehrdeutig.") }
  return rows[0]
}

func dabOptionalOne(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = dabMatches(text, pattern)
  guard rows.count <= 1 else { throw dabInvalid("\(label) ist mehrfach vorhanden.") }
  return rows.first
}

func dabNumber(_ value: String) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "de"))
}

func dabAmount(_ value: String) throws -> Decimal {
  rounded(try dabNumber(value))
}

func dabNote(_ text: String) -> String? {
  guard let label = dabFirst(text, #"^.* ((?:Abrechnungs|Ausf.hrungs)-Nr\.) .*$"#),
    let range = text.range(of: label[0])
  else { return nil }
  let tail = String(text[range.upperBound...])
  let date = #"[\d ]+\.[\d ]+\.[\d ]+"#
  if let number = dabFirst(tail, "^.* (.*) / " + date + ".*$")
    ?? dabFirst(tail, #"^([^ ]+) / "# + date + ".*$")
  {
    return label[1] + " " + number[1].trimmingCharacters(in: .whitespacesAndNewlines)
  }
  if dabFirst(tail, "^/ " + date + ".*$") != nil { return label[1] }
  return nil
}

struct DABMoney {
  let currency: String
  let amount: Decimal
}

struct DABFX {
  let base: String
  let term: String
  let rate: Decimal

  init(base: String, term: String, raw: String) throws {
    let rate = try dabNumber(raw)
    guard base != term, rate > 0 else { throw dabInvalid("Ungültiger Devisenkurs.") }
    self.base = base
    self.term = term
    self.rate = rate
  }

  func rate(to target: String) throws -> Decimal {
    if target == term { return rate }
    guard target == base else { throw dabInvalid("Währung stimmt nicht mit Devisenkurs überein.") }
    let reciprocal = 1 / rate
    let floor = rounded(reciprocal, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return reciprocal - floor > half ? floor + 2 * half : floor
  }

  func convert(_ value: DABMoney, to target: String) throws -> Decimal {
    if value.currency == target { return value.amount }
    if value.currency == base, target == term { return rounded(value.amount * rate) }
    if value.currency == term, target == base { return rounded(value.amount / rate) }
    throw dabInvalid("Währung stimmt nicht mit Devisenkurs überein.")
  }

  func unit(
    _ type: String, money: DABMoney, target: String, securityCurrency: String
  ) throws -> TransactionUnit {
    let converted = try convert(money, to: target)
    guard money.currency != target, target != securityCurrency else {
      return .init(type: type, amount: decimalString(converted), currency: target)
    }
    return .init(
      type: type, amount: decimalString(converted), currency: target,
      forexAmount: decimalString(money.amount), forexCurrency: money.currency,
      exchangeRate: decimalString(try rate(to: target)))
  }
}

func dabUnit(
  _ type: String, money: DABMoney, target: String, securityCurrency: String, fx: DABFX?
) throws -> TransactionUnit {
  if money.currency == target {
    return .init(type: type, amount: decimalString(money.amount), currency: target)
  }
  guard let fx else { throw dabInvalid("Umrechnung von \(money.currency) nach \(target) fehlt.") }
  return try fx.unit(type, money: money, target: target, securityCurrency: securityCurrency)
}

func dabAdjustGross(_ units: inout [TransactionUnit], to expected: Decimal) throws {
  guard let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }),
    decimalValue(units[index].amount) != expected
  else { return }
  var unit = units.remove(at: index)
  guard let rate = unit.exchangeRate.map(decimalValue), rate > 0,
    let forex = unit.forexAmount.map(decimalValue)
  else { throw dabInvalid("Deviseneinheit fehlt.") }
  let low = rounded(forex * (rate - Decimal(string: "0.003")!))
  let high = rounded(forex * (rate + Decimal(string: "0.003")!))
  let inverseLow = rounded((expected - Decimal(string: "0.01")!) / rate, mode: .bankers)
  let inverseHigh = rounded((expected + Decimal(string: "0.01")!) / rate, mode: .bankers)
  if !(low...high).contains(expected) && !(inverseLow...inverseHigh).contains(forex) {
    unit.forexAmount = decimalString(rounded(expected / rate, mode: .bankers))
  }
  unit.amount = decimalString(expected)
  units.append(unit)
}

func dabSecurity(
  _ result: inout ImportPreview, _ context: ImportContext,
  name: String, isin: String, currency: String, wkn: String? = nil
) throws -> Security {
  let security = try importSecurity(
    &result, context, name: name, isin: isin, wkn: wkn, currency: currency)
  guard security.currency == currency else {
    throw dabInvalid("Vorhandene Wertpapierwährung widerspricht dem Beleg.")
  }
  return security
}
