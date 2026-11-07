import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

struct PostfinanceCharge {
  let type: String
  let money: PostfinanceMoney

  var unit: TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(money.amount), currency: money.currency)
  }
}

func postfinanceCharges(_ rows: PostfinanceRows) throws -> [PostfinanceCharge] {
  let rules = [
    ("TAX", #"Abgabe \(Eidg\. Stempelsteuer\)"#),
    ("TAX", #"Quellensteuer \#(postfinanceNumber) ?% \([A-Z]{2}\)"#),
    ("TAX", #"Verrechnungssteuer \#(postfinanceNumber) ?% \([A-Z]{2}\)"#),
    ("TAX", "Umsatzabgabe"),
    ("FEE", "Kommission"),
    ("FEE", "Börsengebühren"),
    ("FEE", "Börsengebühren und sonstige Spesen"),
    ("FEE", "Handelsgebühr"),
  ]
  return try rules.compactMap { type, prefix in
    let matches = rows.matches("^" + prefix + #" ([A-Z]{3}) (\#(postfinanceNumber))$"#)
    guard matches.count <= 1 else {
      throw PortfolioIOError.invalid("PostFinance: Steuern oder Gebühren sind mehrdeutig")
    }
    return try matches.first.map { PostfinanceCharge(type: type, money: try PostfinanceMoney($0)) }
  }
}

func postfinanceTradeUnits(
  _ rows: PostfinanceRows, gross: PostfinanceMoney, cash: PostfinanceMoney, bought: Bool,
  legacy: Bool
) throws -> [TransactionUnit] {
  let charges = try postfinanceCharges(rows)
  let sign = Decimal(bought ? 1 : -1)
  let tradeCharges = charges.filter { $0.money.currency == gross.currency }
    .reduce(Decimal.zero) { $0 + $1.money.amount }
  let total = try PostfinanceMoney(
    rows.one(
      #"^Total ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Total in Handelswährung"))
  let expectedTotal =
    gross.amount + (legacy && cash.currency == gross.currency ? 0 : sign * tradeCharges)
  guard total.currency == gross.currency, total.amount == expectedTotal else {
    throw PortfolioIOError.invalid("PostFinance: Total in Handelswährung widerspricht dem Kurswert")
  }

  if cash.currency == gross.currency {
    guard charges.allSatisfy({ $0.money.currency == cash.currency }),
      cash.amount == gross.amount + sign * tradeCharges,
      !rows.has(#"^(?:Wechselkurs|Total in Kontowährung) "#)
    else {
      throw PortfolioIOError.invalid(
        "PostFinance: Kurswert, Gebühren und Nettobetrag widersprechen sich")
    }
    return charges.map(\.unit)
  }

  let rate: String
  let printedConverted: PostfinanceMoney
  if legacy {
    rate = try postfinanceAmount(
      rows.one(
        #"^Wechselkurs (\#(postfinanceNumber))$"#, "Wechselkurs")[1], precision: 12)
    printedConverted = try PostfinanceMoney(
      rows.one(
        #"^([A-Z]{3}) (\#(postfinanceNumber))$"#, "Umrechnung in Kontowährung"))
  } else {
    let columns = try rows.one(
      #"^Total in Kontowährung zum Kurs von ([A-Z]{3})/([A-Z]{3}) (\#(postfinanceNumber)) (?:([A-Z]{3}) )?(\#(postfinanceNumber))$"#,
      "Währungsumrechnung")
    guard columns[1] == gross.currency, columns[2] == cash.currency,
      columns[4].isEmpty || columns[4] == cash.currency
    else { throw PortfolioIOError.invalid("PostFinance: Währungspaar passt nicht zur Ausführung") }
    rate = try postfinanceAmount(columns[3], precision: 12)
    printedConverted = try PostfinanceMoney(currency: cash.currency, amount: columns[5])
  }
  let multiplier = decimalValue(rate)
  guard multiplier > 0 else {
    throw PortfolioIOError.invalid("PostFinance: ungültiger Wechselkurs")
  }
  let allowed = Decimal(string: legacy && cash.currency == "CHF" ? "0.05" : "0.01")!
  let localCharges = charges.filter { $0.money.currency == cash.currency }
    .reduce(Decimal.zero) { $0 + $1.money.amount }
  guard printedConverted.currency == cash.currency,
    printedConverted.amount + sign * localCharges == cash.amount,
    abs(rounded(total.amount * multiplier) - printedConverted.amount) <= allowed
  else {
    throw PortfolioIOError.invalid("PostFinance: gedruckte Umrechnung passt nicht zum Nettobetrag")
  }

  let chargeUnits = try charges.map { charge -> TransactionUnit in
    if charge.money.currency == cash.currency { return charge.unit }
    guard charge.money.currency == gross.currency else {
      throw PortfolioIOError.invalid("PostFinance: Kostenwährung passt nicht zum Währungspaar")
    }
    return TransactionUnit(
      type: charge.type, amount: decimalString(rounded(charge.money.amount * multiplier)),
      currency: cash.currency, forexAmount: decimalString(charge.money.amount),
      forexCurrency: gross.currency, exchangeRate: rate)
  }
  let reconciled =
    cash.amount - sign * chargeUnits.reduce(Decimal.zero, { $0 + decimalValue($1.amount) })
  guard reconciled > 0, abs(rounded(gross.amount * multiplier) - reconciled) <= allowed else {
    throw PortfolioIOError.invalid("PostFinance: Bruttowert kann nicht abgestimmt werden")
  }
  let grossUnit = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(reconciled), currency: cash.currency,
    forexAmount: decimalString(gross.amount), forexCurrency: gross.currency, exchangeRate: rate)
  return legacy ? chargeUnits + [grossUnit] : [grossUnit] + chargeUnits
}

func postfinanceAccountCurrency(_ rows: PostfinanceRows) throws -> String {
  let currencies = Set(
    rows.matches(
      #"^(?:Kontonummer|IBAN) [0-9A-Za-z -]+ ([A-Z]{3})$"#
    ).map { $0[1] })
  guard currencies.count == 1, let currency = currencies.first else {
    throw PortfolioIOError.invalid("PostFinance: Kontowährung fehlt oder ist mehrdeutig")
  }
  return currency
}

func postfinancePeriodDate(_ raw: String, year: String) throws -> String {
  if raw.count == 10 { return raw }
  let digits = Array(raw)
  guard digits.count == 6, String(digits[4...]) == String(year.suffix(2)) else {
    throw PortfolioIOError.invalid("PostFinance: Abschlussdatum widerspricht dem Abrechnungsjahr")
  }
  return String(digits[0...1]) + "." + String(digits[2...3]) + "." + year
}

func postfinanceInterest(
  _ rows: PostfinanceRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let header = try rows.one(
    #"^Zinsabschluss ((\#(postfinanceDay)) [-–] (\#(postfinanceDay))) Datum: \#(postfinanceDay)$"#,
    "Zinsperiode")
  let start = try rows.one(
    #"^(\#(postfinanceDay)) Kontostand (-?\#(postfinanceNumber))$"#, "Kontostand vor Abschluss")
  let end = try rows.one(
    #"^(\#(postfinanceDay)) Kontostand nach Zinsabschluss (-?\#(postfinanceNumber))$"#,
    "Kontostand nach Abschluss")
  let year = String(end[1].suffix(4))
  let currency = try postfinanceAccountCurrency(rows)
  let datePattern = #"(?:\#(postfinanceDay)|[0-9]{6})"#
  let interest = rows.matches(
    #"^(\#(datePattern)) ([-–]) (\#(datePattern)) \#(postfinanceNumber) ?% (\#(postfinanceNumber))$"#
  )
  let tax = rows.matches(
    #"^Verrechnungssteuer \#(postfinanceNumber) ?% (\#(postfinanceNumber))$"#,
    options: .caseInsensitive)
  guard !interest.isEmpty, tax.count <= 1, start[1] == end[1], end[1] == header[3] else {
    throw PortfolioIOError.invalid("PostFinance: Abschlusszeilen passen nicht zur Zinsperiode")
  }
  var gross = Decimal.zero
  var priorEnd: String?
  for item in interest {
    let from = try postfinancePeriodDate(item[1], year: year)
    let to = try postfinancePeriodDate(item[3], year: year)
    let fromISO = try importDate(from)
    let toISO = try importDate(to)
    let amount = try postfinanceAmount(item[4])
    guard fromISO <= toISO, try fromISO >= importDate(header[2]),
      try toISO <= importDate(header[3]),
      priorEnd.map({ $0 < fromISO }) ?? true, decimalValue(amount) > 0
    else {
      throw PortfolioIOError.invalid(
        "PostFinance: Zinszeiträume oder Teilbeträge widersprechen sich")
    }
    priorEnd = toISO
    gross += decimalValue(amount)
    try appendImportTransaction(
      &preview, context, type: "INTEREST", date: toISO, amount: amount, currency: currency,
      note: from + " " + (item[1].count == 6 ? "-" : item[2]) + " " + to)
  }
  let taxAmount = try tax.first.map { try postfinanceAmount($0[1]) } ?? "0"
  guard
    try decimalValue(postfinanceAmount(end[2])) - decimalValue(postfinanceAmount(start[2]))
      == gross - decimalValue(taxAmount)
  else {
    throw PortfolioIOError.invalid(
      "PostFinance: Nettozins stimmt nicht mit der Saldodifferenz überein")
  }

  if decimalValue(taxAmount) > 0 {
    try appendImportTransaction(
      &preview, context, type: "TAXES", date: importDate(end[1]), amount: taxAmount,
      currency: currency,
      note: "Verrechnungssteuer " + header[1])
  }
  let fees = rows.matches(#"^Gebührenausweis ((\#(postfinanceDay)) [-–] (\#(postfinanceDay)))$"#)
  if !fees.isEmpty || rows.has(#"^Zusammenstellung der belasteten Kontoführungsgebühr:"#) {
    guard fees.count == 1, let period = fees.first else {
      throw PortfolioIOError.invalid("PostFinance: Gebührenausweis ist mehrdeutig")
    }
    let money = try PostfinanceMoney(
      rows.one(
        #"^Zusammenstellung der belasteten Kontoführungsgebühr: ([A-Z]{3}) (\#(postfinanceNumber))$"#,
        "Jahresgebühr"))
    guard money.currency == currency, money.amount > 0,
      try importDate(period[2]) <= importDate(period[3])
    else { throw PortfolioIOError.invalid("PostFinance: Gebührenausweis ist widersprüchlich") }
    try appendImportTransaction(
      &preview, context, type: "FEES", date: importDate(period[3]),
      amount: decimalString(money.amount),
      currency: currency, note: "Gebührenausweis " + period[1])
  }
}
