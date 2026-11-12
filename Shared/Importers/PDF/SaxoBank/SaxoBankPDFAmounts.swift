import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private struct SaxoTradeRow {
  let type: String
  let id: String
  let original: Decimal
  let rate: Decimal
  let conversion: Decimal
  let booked: Decimal
  let dates: [String]

  init(type: String, fields: [String]) throws {
    self.type = type
    id = fields[2]
    original = try saxoValue(fields[3])
    rate = try saxoValue(fields[4], precision: 12)
    conversion = try saxoValue(fields[5])
    booked = try saxoValue(fields[6])
    dates = regexMatches(fields[0], saxoDatePattern).map { $0[0] }
  }
}

func saxoTradeDetails(
  _ rows: SaxoRows, traded: Decimal, securityCurrency: String, currency: String, bought: Bool,
  bond: Bool
) throws -> (cash: Decimal, units: [TransactionUnit], bondNote: String?,
             feeRefund: (amount: Decimal, id: String, date: String)?) {
  let currencyRows = rows.matches(#"^ID ([A-Z]{3}) ([A-Z]{3}) ([A-Z]{3})$"#)
  guard !currencyRows.isEmpty,
    currencyRows.allSatisfy({ $0[1] == securityCurrency && $0[2] == currency && $0[3] == currency }
    ),
    rows.matches(#"^Trade details, ([A-Z]{3})$"#).allSatisfy({ $0[1] == currency })
  else {
    throw PortfolioIOError.invalid("Saxo Bank: Währungen der Handelstabelle widersprechen sich")
  }

  let net = try rows.one(
    #"^(?:Nettobetrag|Net Amount) - - - - - (\#(saxoAmount)) (\#(saxoAmount))$"#, "Nettobetrag")
  let cash = try saxoValue(net[2])
  let totalConversion = try saxoValue(net[1])
  guard cash != 0, (cash < 0) == bought else {
    throw PortfolioIOError.invalid("Saxo Bank: Nettobetrag widerspricht der Handelsrichtung")
  }
  let bookingPattern =
    #"^(?:(.+?) )?([0-9]+) \#(saxoDatePattern) \#(saxoDatePattern) (\#(saxoAmount)) (\#(saxoNumber)) (\#(saxoAmount)) (\#(saxoAmount))$"#
  let knownTypes = [
    "Aktienbetrag": "principal", "Share Amount": "principal", "Bond Traded Value": "principal",
    "Stempelgebühr": "stamp", "Swiss Stamp Duty": "stampFee", "Belgium Stock": "stockFee",
    "Provision": "commission", "Commission": "commission", "Bond Accrued": "interest",
    "Kundenprovisionsgu": "commissionRefund",
  ]
  var bookings: [SaxoTradeRow] = []
  var accruedText: String?
  let bookingStart = #"^(?:.+? )?[0-9]+ \#(saxoDatePattern) \#(saxoDatePattern) "#
  for index in rows.lines.indices where regexFirst(rows.lines[index], bookingStart) != nil {
    guard let fields = regexFirst(rows.lines[index], bookingPattern) else {
      throw PortfolioIOError.invalid("Saxo Bank: Buchungszeile im Handel ist unvollständig")
    }
    let label = fields[1].isEmpty && index > 0 ? rows.lines[index - 1] : fields[1]
    guard let type = knownTypes[label],
      !bookings.contains(where: { $0.type == type || $0.id == fields[2] })
    else {
      throw PortfolioIOError.invalid(
        "Saxo Bank: Buchungszeile im Handel ist nicht eindeutig zugeordnet")
    }
    let item = try SaxoTradeRow(type: type, fields: fields)
    if type == "commissionRefund" {
      guard index + 1 < rows.lines.count, rows.lines[index + 1] == "tschrift" else {
        throw PortfolioIOError.invalid("Saxo Bank: the commission credit label is incomplete.")
      }
    }
    if type == "interest" {
      guard bond, index + 1 < rows.lines.count, rows.lines[index + 1] == "Interest" else {
        throw PortfolioIOError.invalid(
          "Saxo Bank: Stückzinsen lassen sich nicht der Anleihe zuordnen")
      }
      accruedText = "Bond Accrued " + String(fields[3].dropFirst()) + " " + currency
    }
    bookings.append(item)
  }
  guard let principal = bookings.first(where: { $0.type == "principal" }), principal.rate > 0,
    bookings.allSatisfy({ $0.rate == principal.rate }),
    bookings.reduce(Decimal.zero, { $0 + $1.booked }) == cash,
    bookings.reduce(Decimal.zero, { $0 + $1.conversion }) == totalConversion,
    principal.original + (bookings.first { $0.type == "interest" }?.original ?? .zero) == traded,
    principal.booked != 0, (principal.booked < 0) == bought,
    bookings.filter({ $0.type != "principal" && $0.type != "commissionRefund" }).allSatisfy({ $0.booked < 0 && $0.original < 0 }),
    bookings.allSatisfy({ $0.conversion <= 0 })
  else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Kurswert, Buchungen und Nettobetrag stimmen nicht überein")
  }
  let sameCurrency = currency == securityCurrency
  let refund = bookings.first { $0.type == "commissionRefund" }
  if let refund {
    guard let commission = bookings.first(where: { $0.type == "commission" }),
      !bought, !bond, sameCurrency, refund.booked > 0, refund.original > 0, refund.conversion == 0,
      refund.original == abs(commission.original), refund.booked == abs(commission.booked),
      refund.dates.count == 2, refund.dates == principal.dates, refund.dates == commission.dates,
      cash > refund.booked else {
      throw PortfolioIOError.invalid("Saxo Bank: the commission credit needs a matching same-currency sale and commission debit.")
    }
  }
  if sameCurrency {
    guard principal.rate == 1,
      bookings.allSatisfy({ $0.original == $0.booked && $0.conversion == 0 })
    else {
      throw PortfolioIOError.invalid("Saxo Bank: Unerwartete Umrechnung in derselben Währung")
    }
  } else {
    // The report can truncate the printed exchange rate for each row.
    let tolerance = Decimal(string: "0.02")!
    guard bookings.allSatisfy({ abs($0.original * $0.rate - $0.booked) <= tolerance }),
      !bond, !bookings.contains(where: { $0.type == "stampFee" || $0.type == "stockFee" })
    else {
      throw PortfolioIOError.invalid(
        "Saxo Bank: Währungsumrechnung des Kurswerts ist nicht eindeutig")
    }
  }

  var units: [TransactionUnit] = []
  func add(_ type: String, _ amount: Decimal) throws {
    guard amount >= 0 else {
      throw PortfolioIOError.invalid("Saxo Bank: Abzüge sind widersprüchlich")
    }
    if amount > 0 {
      units.append(TransactionUnit(type: type, amount: decimalString(amount), currency: currency))
    }
  }
  let stamp = bookings.first { $0.type == "stamp" }
  if let stamp { try add("TAX", abs(stamp.booked) - abs(stamp.conversion)) }
  if let commission = bookings.first(where: { $0.type == "commission" }) {
    try add("FEE", abs(commission.booked) + abs(commission.conversion))
  }
  if let interest = bookings.first(where: { $0.type == "interest" }) {
    try add("FEE", abs(interest.original))
  }
  if let stamp { try add("FEE", abs(stamp.conversion)) }
  if let stampFee = bookings.first(where: { $0.type == "stampFee" }) {
    try add("FEE", abs(stampFee.original))
  }
  try add("FEE", abs(principal.conversion))
  if let stockFee = bookings.first(where: { $0.type == "stockFee" }) {
    try add("FEE", abs(stockFee.original))
  }

  let deductions = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let tradeCash = abs(cash) - (refund?.booked ?? 0)
  let adjusted = tradeCash + (bought ? -deductions : deductions)
  guard adjusted > 0, !sameCurrency || adjusted == abs(principal.booked) else {
    throw PortfolioIOError.invalid("Saxo Bank: Bruttowert kann nicht abgestimmt werden")
  }
  if !sameCurrency {
    // PP corrects the gross value based on the posted net amount, then converts it back.
    units.append(
      TransactionUnit(
        type: "GROSS_VALUE", amount: decimalString(adjusted), currency: currency,
        forexAmount: decimalString(rounded(adjusted / principal.rate)),
        forexCurrency: securityCurrency,
        exchangeRate: decimalString(principal.rate)))
  }
  let feeRefund = try refund.map { credit in
    let date = try saxoDate(credit.dates[0])
    guard try saxoDate(credit.dates[1]) >= date else {
      throw PortfolioIOError.invalid("Saxo Bank: the commission credit value date precedes its trade date.")
    }
    return (amount: credit.booked, id: credit.id, date: date)
  }
  return (tradeCash, units, accruedText, feeRefund)
}

func saxoInterest(
  _ rows: SaxoRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let currency = try rows.currency()
  let event = try rows.one(
    #"^Event Interest Amount (\#(saxoNumber)) ([A-Z]{3})$"#, "Zinsbetrag")
  let booking = try rows.one(
    #"^Interest [0-9]+ (\#(saxoDatePattern)) (\#(saxoNumber)) ([A-Z]{3}) (\#(saxoNumber)) (\#(saxoNumber))$"#,
    "Zinsbuchung")
  let net = try rows.one(
    #"^Net Amount - - (\#(saxoNumber)) ([A-Z]{3}) (\#(saxoNumber)) (\#(saxoNumber))$"#,
    "Nettozins")
  let amount = try saxoValue(net[4])
  guard amount > 0, event[2] == currency, booking[3] == currency, net[2] == currency,
    try saxoValue(event[1]) == amount, try saxoValue(booking[2]) == amount,
    try saxoValue(booking[4], precision: 12) == 1, try saxoValue(booking[5]) == amount,
    try saxoValue(net[1]) == amount, try saxoValue(net[3], precision: 12) == 1
  else {
    throw PortfolioIOError.invalid("Saxo Bank: Zinsbuchung und Nettobetrag widersprechen sich")
  }
  try appendImportTransaction(
    &preview, context, type: "INTEREST", date: saxoDate(booking[1]), amount: decimalString(amount),
    currency: currency)
}

func saxoTransfer(
  _ rows: SaxoRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let currency = try rows.currency()
  let row = try rows.one(
    #"^(Einlage|Deposit|Withdrawal) ([0-9]+) \#(saxoDatePattern) (\#(saxoDatePattern)) (\#(saxoAmount)) (\#(saxoNumber)) (\#(saxoAmount)) (\#(saxoAmount))$"#,
    "Geldtransfer")
  let codes = try rows.one(#"^([A-Z]{3}) ([A-Z]{3})$"#, "Transferwährungen")
  let paid = try saxoValue(row[4])
  let rate = try saxoValue(row[5], precision: 12)
  let fee = try saxoValue(row[6])
  let amount = try saxoValue(row[7])
  let debit = row[1] == "Withdrawal"
  guard codes[2] == currency, amount != 0, (amount < 0) == debit, (paid < 0) == debit,
    rate > 0, fee <= 0, abs(rounded(paid * rate) - amount) <= Decimal(string: "0.01")!,
    codes[1] != currency || (rate == 1 && fee == 0)
  else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Währung, Richtung oder Betrag des Transfers ist unklar")
  }
  try appendImportTransaction(
    &preview, context, type: debit ? "REMOVAL" : "DEPOSIT", date: saxoDate(row[3]),
    amount: decimalString(abs(amount)), currency: currency, note: row[2])
}

func saxoAccount(
  _ rows: SaxoRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let currency = try rows.currency()
  let header = try rows.one(#"^Konten : ([0-9/]+)$"#, "Kontonummer")[1]
  let account = try rows.one(
    #"^Kontoauszug, ([0-9/]+) \(Iban:[A-Za-z0-9]+\), ([A-Z]{3})$"#, "Kontoübersicht")
  let summary = try rows.one(
    #"^(\#(saxoAmount)) (\#(saxoNumber)) (\#(saxoNumber)) (\#(saxoAmount)) \#(saxoAmount)$"#,
    "Saldoübersicht")
  var balance = try saxoValue(summary[1])
  var credits = Decimal.zero
  let statements = rows.lines.filter {
    regexFirst($0, #"^\#(saxoDatePattern) \#(saxoDatePattern) "#) != nil
  }
  guard header == account[1], currency == account[2], !statements.isEmpty,
    try saxoValue(summary[3]) == 0
  else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Kontobericht enthält nicht zuordenbare Konten oder Abbuchungen")
  }
  for line in statements {
    guard
      let entry = regexFirst(
        line,
        #"^\#(saxoDatePattern) (\#(saxoDatePattern)) DEPOSIT \([0-9]+, [0-9]+\) (\#(saxoNumber)) (\#(saxoAmount))$"#
      )
    else {
      throw PortfolioIOError.invalid("Saxo Bank: Kontobericht enthält nicht zuordenbare Buchungen")
    }
    let credit = try saxoValue(entry[2])
    balance += credit
    credits += credit
    guard credit > 0, try balance == saxoValue(entry[3]) else {
      throw PortfolioIOError.invalid(
        "Saxo Bank: Kontobericht stimmt nicht mit dem Zwischenstand überein")
    }
    try appendImportTransaction(
      &preview, context, type: "DEPOSIT", date: saxoDate(entry[1]), amount: decimalString(credit),
      currency: currency)
  }
  guard try credits == saxoValue(summary[2]), try balance == saxoValue(summary[4]) else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Einlagen stimmen nicht mit der Saldoübersicht überein")
  }
}
