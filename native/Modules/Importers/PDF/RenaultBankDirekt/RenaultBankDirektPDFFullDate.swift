import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on RenaultBankDirektPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private struct RenaultFullRow {
  let date: String
  let label: String
  let reference: String
  let amount: Decimal
  let valueDay: String
  let balance: Decimal

  init(_ line: String) throws {
    guard
      let fields = regexFirst(
        line,
        #"^(\#(renaultDay)) (\S+) (\S+) (-?\#(renaultNumber)) (\#(renaultDay)) (-?\#(renaultNumber))$"#
      )
    else { throw renaultError("Buchungszeile mit fortlaufendem Saldo ist nicht eindeutig lesbar") }
    date = try importDate(fields[1])
    label = fields[2]
    reference = fields[3]
    amount = try renaultAmount(fields[4])
    valueDay = fields[5]
    balance = try renaultAmount(fields[6])
  }

  var taxOrder: Int? {
    switch label {
    case "Kapitalertragsteuer", "Kapitalertragssteuer": 0
    case "Solidaritätszuschlag": 1
    case "Kirchensteuer": 2
    default: nil
    }
  }

  func matchesInterest(_ interest: Self) -> Bool {
    date == interest.date && valueDay == interest.valueDay && reference == interest.reference
  }
}

func renaultFullDateStatement(
  _ rows: RenaultRows, tablePattern: String
) throws -> (currency: String, bookings: [RenaultBooking]) {
  try rows.verifyPages(#"^Seite ([0-9]+) von ([0-9]+)$"#)
  let headers = rows.lines.compactMap { regexFirst($0, tablePattern) }
  guard let currency = headers.first?[1],
    headers.allSatisfy({ $0[1] == currency && $0[2] == currency })
  else { throw renaultError("Tabellenwährungen stimmen nicht überein") }
  let (first, opening) = try rows.one(
    #"^(\#(renaultDay)) Anfangssaldo (-?\#(renaultNumber))$"#, label: "Anfangssaldo")
  let (last, closing) = try rows.one(
    #"^Schlusssaldo in ([A-Z]{3}) (-?\#(renaultNumber))$"#, label: "Schlusssaldo")
  let rowIndices = rows.lines.indices.filter {
    regexFirst(rows.lines[$0], #"^\#(renaultDay) "#) != nil && $0 != first
  }
  guard closing[1] == currency, first < last, !rowIndices.isEmpty,
    rowIndices.allSatisfy({ first < $0 && $0 < last })
  else { throw renaultError("Buchungen lassen sich den Salden nicht zuordnen") }

  var previousDate = try importDate(opening[1])
  var balance = try renaultAmount(opening[2])
  let entries = try rowIndices.map { index in
    let row = try RenaultFullRow(rows.lines[index])
    guard row.date >= previousDate, balance + row.amount == row.balance else {
      throw renaultError("Fortlaufender Saldo oder Buchungsdatum ist widersprüchlich")
    }
    previousDate = row.date
    balance = row.balance
    return row
  }
  guard try balance == renaultAmount(closing[2]) else {
    throw renaultError("Buchungen stimmen nicht mit dem Schlusssaldo überein")
  }
  let bookings = try renaultFullBookings(entries, currency: currency)
  return (currency, bookings)
}

private func renaultFullBookings(
  _ entries: [RenaultFullRow], currency: String
) throws -> [RenaultBooking] {
  var bookings: [RenaultBooking] = []
  var index = 0
  while index < entries.count {
    let row = entries[index]
    index += 1
    switch row.label {
    case "Zahlungseingang", "Überweisung":
      bookings.append(
        RenaultBooking(
          type: row.amount < 0 ? "REMOVAL" : "DEPOSIT", date: row.date,
          amount: abs(row.amount), note: nil))
    case "Bonuszinsen" where row.amount >= 0:
      bookings.append(
        RenaultBooking(
          type: "INTEREST", date: row.date, amount: row.amount, note: row.label, order: 1))
    case "Habenzinsen":
      var taxes: [Int: Decimal] = [:]
      while index < entries.count, let order = entries[index].taxOrder {
        let tax = entries[index]
        guard row.amount >= 0, tax.amount < 0, taxes[order] == nil, tax.matchesInterest(row)
        else { throw renaultError("Steuerzeile ist keinem eindeutigen Zinsabschluss zugeordnet") }
        taxes[order] = abs(tax.amount)
        index += 1
      }
      let net = abs(row.amount) - taxes.values.reduce(Decimal.zero, +)
      guard net >= 0 else { throw renaultError("Steuer übersteigt den Zinsbetrag") }
      let units = taxes.keys.sorted().compactMap { key in
        taxes[key].map {
          TransactionUnit(type: "TAX", amount: decimalString($0), currency: currency)
        }
      }
      bookings.append(
        RenaultBooking(
          type: row.amount < 0 ? "INTEREST_CHARGE" : "INTEREST", date: row.date,
          amount: net, note: nil, units: units, order: 2))
    default:
      throw renaultError("Kontoauszug enthält eine nicht unterstützte Buchungsart")
    }
  }
  return bookings
}
