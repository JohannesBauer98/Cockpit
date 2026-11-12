import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let postfinanceShortDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{2}"#

private struct PostfinanceStatementBooking {
  let type: String
  let note: String
  let date: String
  let amount: String

  var signedAmount: Decimal {
    let value = decimalValue(amount)
    return type == "DEPOSIT" || type == "INTEREST" ? value : -value
  }
}

func postfinanceAccount(
  _ rows: PostfinanceRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let headers = rows.matches(
    #"^Kontoauszug (\#(postfinanceDay)) [-–] (\#(postfinanceDay))(?: Datum: \#(postfinanceDay))?$"#)
  let pages = rows.matches(#"(?:^| )Seite:? ([0-9]+) / ([0-9]+)$"#)
  let accounts = Set(
    rows.matches(
      #"^Kontonummer ([0-9 -]+?)(?: [A-Z]{3}| Datum: .+)?$"#
    ).map {
      $0[1].filter { !$0.isWhitespace }
    })
  guard let period = headers.first, headers.allSatisfy({ $0[1...] == period[1...] }),
    accounts.count == 1,
    (pages.isEmpty && headers.count == 1)
      || (pages.count == headers.count
        && pages.enumerated().allSatisfy({
          Int($0.element[1]) == $0.offset + 1 && Int($0.element[2]) == pages.count
        }))
  else {
    throw PortfolioIOError.invalid("PostFinance: Kontonummer, Zeitraum oder Seitenfolge ist unklar")
  }

  let currency = try postfinanceAccountCurrency(rows)
  let openingDate = try importDate(period[1])
  let closingDate = try importDate(period[2])
  let balancePattern = #"^(\#(postfinanceShortDay)) Kontostand (-?\#(postfinanceNumber))$"#
  let positions = rows.lines.indices.filter { regexFirst(rows.lines[$0], balancePattern) != nil }
  guard positions.count == 2,
    let opening = regexFirst(rows.lines[positions[0]], balancePattern),
    let closing = regexFirst(rows.lines[positions[1]], balancePattern),
    closing[1] == String(period[2].prefix(6) + period[2].suffix(2))
  else { throw PortfolioIOError.invalid("PostFinance: Anfangs- oder Endsaldo fehlt") }
  var balance = decimalValue(try postfinanceAmount(opening[2]))
  var bookings: [PostfinanceStatementBooking] = []
  var securitiesRows = 0
  var securitiesCash = Decimal.zero
  var credits = Decimal.zero, debits = Decimal.zero
  let pattern =
    #"^(?:(\#(postfinanceShortDay)) )?(.+?) (\#(postfinanceNumber)) (\#(postfinanceShortDay))(?: (-?\#(postfinanceNumber)))?$"#

  func isoDate(_ raw: String) throws -> String {
    try importDate(String(raw.prefix(6)) + "20" + String(raw.suffix(2)))
  }

  var bookingDate: String?
  for index in (positions[0] + 1)..<positions[1] {
    guard let fields = regexFirst(rows.lines[index], pattern),
      !fields[2].hasPrefix("Kontostand")
    else { continue }
    let following = index + 1 < rows.lines.count ? rows.lines[index + 1] : ""
    if !fields[1].isEmpty { bookingDate = try isoDate(fields[1]) }
    guard let bookingDate, bookingDate >= openingDate, bookingDate <= closingDate else {
      throw PortfolioIOError.invalid(
        "PostFinance: Buchungstag liegt außerhalb des Auszugszeitraums")
    }
    let amount = try postfinanceAmount(fields[3])
    let valueDate = try isoDate(fields[4])
    let securities = ["NETTOAUSSCHÜTTUNG", "ZEICHNUNG VON FONDSANTEILEN"].contains(fields[2])
    let classification: (String, String, String)
    if securities {
      let end = ((index + 1)..<positions[1]).first { regexFirst(rows.lines[$0], pattern) != nil }
        ?? positions[1]
      let isins = rows.lines[(index + 1)..<end].compactMap {
        regexFirst($0, #"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#)?[1]
      }
      guard isins.count == 1 else {
        throw PortfolioIOError.invalid("PostFinance: the securities cash row needs its explicit ISIN block.")
      }
      classification = (fields[2] == "NETTOAUSSCHÜTTUNG" ? "DEPOSIT" : "REMOVAL", fields[2], valueDate)
    } else {
      var label = fields[2]
      if regexFirst(label, #"^ZINSABSCHLUSS \#(postfinanceDay) [-–]$"#) != nil,
        regexFirst(following, "^" + postfinanceDay + "$") != nil {
        label += " " + following
      }
      classification = try postfinanceStatementType(label, following: following, date: valueDate)
    }
    let booking = PostfinanceStatementBooking(
      type: classification.0, note: classification.1, date: classification.2, amount: amount)
    balance += booking.signedAmount
    if booking.signedAmount >= 0 { credits += booking.signedAmount }
    else { debits -= booking.signedAmount }
    if !fields[5].isEmpty, try balance != decimalValue(postfinanceAmount(fields[5])) {
      throw PortfolioIOError.invalid(
        "PostFinance: Buchung stimmt nicht mit dem gedruckten Zwischensaldo überein")
    }
    if securities {
      securitiesRows += 1
      securitiesCash += booking.signedAmount
      continue
    }
    if decimalValue(amount) > 0 { bookings.append(booking) }
  }
  let totals = rows.matches(#"^Total (\#(postfinanceNumber)) (\#(postfinanceNumber))$"#)
  guard totals.count <= 1 else {
    throw PortfolioIOError.invalid("PostFinance: the statement credit and debit totals do not reconcile.")
  }
  if let total = totals.first {
    let printedCredits = decimalValue(try postfinanceAmount(total[1]))
    let printedDebits = decimalValue(try postfinanceAmount(total[2]))
    guard printedCredits == credits, printedDebits == debits else {
      throw PortfolioIOError.invalid("PostFinance: the statement credit and debit totals do not reconcile.")
    }
  }
  guard !bookings.isEmpty, try balance == decimalValue(postfinanceAmount(closing[2])) else {
    throw PortfolioIOError.invalid(
      "PostFinance: Buchungssumme stimmt nicht mit dem Endsaldo überein")
  }
  for type in ["REMOVAL", "DEPOSIT", "FEES", "INTEREST"] {
    for booking in bookings where booking.type == type {
      try appendImportTransaction(
        &preview, context, type: booking.type, date: booking.date, amount: booking.amount,
        currency: currency, note: booking.note.isEmpty ? nil : booking.note)
    }
  }
  if securitiesRows > 0 {
    preview.warnings.append("PostFinance: \(securitiesRows) securities cash rows were reconciled but not booked, matching PP 0.90.0. Their net cash movement is \(decimalString(securitiesCash)) \(currency). Import the separate securities statements for these distributions and subscriptions; this account statement does not supply all trade details.")
  }
}

private func postfinanceStatementType(
  _ label: String, following: String, date: String
) throws -> (String, String, String) {
  let fixed: [String: (String, String)] = [
    "ÜBERTRAG AUF KONTO": ("REMOVAL", "Übertrag auf Konto"),
    "ÜBERTRAG A UF K ONTO": ("REMOVAL", "Übertrag auf Konto"),
    "ÜBERTRAG AUS KONTO": ("DEPOSIT", "Übertrag aus Konto"),
    "ÜBERTRAG A US K ONTO": ("DEPOSIT", "Übertrag aus Konto"),
    "ÜBERWEISUNG AUF KONTO": ("REMOVAL", "Überweisung"),
    "LASTSCHRIFT": ("REMOVAL", "Lastschrift"),
    "AUFTRAG DEBIT DIRECT": ("REMOVAL", "Auftrag DEBIT DIRECT"),
    "ESR": ("REMOVAL", "Oranger Einzahlungsschein"),
    "ONLINE-SHOPPING": ("REMOVAL", "Online-Shopping"),
    "GUTSCHRIFT": ("DEPOSIT", "Gutschrift"),
    "GIRO AUSLAND": ("DEPOSIT", "Giro Ausland"),
    "GIRO AUS KONTO": ("DEPOSIT", "Giro aus Konto"),
    "DEPOTGEBÜHREN": ("FEES", "Depotgebühr"),
    "JAHRESPREIS LOGIN": ("FEES", "Jahrespreis Login"),
    "FÜR GIRO INTERNATIONAL (SEPA)": ("FEES", "Überweisungsgebühr (SEPA)"),
    "PREIS FÜR EINZAHLUNGEN AM SCHALTER": ("FEES", "Einzahlungen am Schalter"),
  ]
  if let match = fixed[label] { return (match.0, match.1, date) }
  if label == "ÜBERTRAG" {
    if following.hasPrefix("AUF KONTO ") { return ("REMOVAL", "Übertrag auf Konto", date) }
    if following.hasPrefix("AUS KONTO ") { return ("DEPOSIT", "Übertrag aus Konto", date) }
  }
  if label.hasPrefix("TWINT ") {
    if label.contains("EMPFANGEN") { return ("DEPOSIT", "TWINT Geld empfangen", date) }
    if label.contains("SENDEN") { return ("REMOVAL", "TWINT Geld senden", date) }
    if label.contains("KAUF/DIENSTLEISTUNG") {
      return ("REMOVAL", "TWINT Kauf/Dienstleistung", date)
    }
  }
  let cardTypes = [
    (#"^PF PAY KAUF/ONLINE(?:[- ]SHOPPING| S HOPPING)"#, "PF Pay Kauf/Online Shopping"),
    (#"^KAUF/ONLINE(?:[- ]SHOPPING| S HOPPING)"#, "Kauf/Online Shopping"),
    (#"^(?:GOOGLE PAY )?KAUF/DIENSTLEISTUNG"#, "Kauf/Dienstleistung"),
    ("^BARGELDBEZUG", "Bargeldbezug"),
  ]
  for (prefix, note) in cardTypes {
    if let match = regexFirst(label, prefix + #"(?: VOM(?: (\#(postfinanceDay)))?)?$"#) {
      return ("REMOVAL", match[1].isEmpty ? note : note + " vom " + match[1], date)
    }
  }
  if let match = regexFirst(label, #"^AUFTRAG (.+LASTSCHRIFT)$"#) {
    let note = match[1].filter { !$0.isWhitespace }
      .replacingOccurrences(of: "BASISLASTSCHRIFT", with: "Basislastschrift")
    return ("REMOVAL", "Auftrag " + note, date)
  }
  if label.hasPrefix("E-FINANCE ") { return ("REMOVAL", label, date) }
  if label.hasPrefix("GIRO "), label.hasSuffix(" (SEPA)") {
    return ("REMOVAL", "Giro Internation (SEPA)", date)
  }
  if label.hasPrefix("GIRO AUS ONLINE-SIC ") { return ("DEPOSIT", "Giro aus Online-SIC", date) }
  if label.hasPrefix("GUTSCHRIFT VON FREMDBANK ") {
    return ("DEPOSIT", "Gutschrift von Fremdbank", date)
  }
  if label == "GUTSCHRIFT ONLINE SHOPPING" {
    return ("DEPOSIT", "Gutschrift Online Shopping", date)
  }
  if label.hasSuffix(" EINZAHLUNGSSCHEIN/QR-ZAHLTEIL") {
    return ("DEPOSIT", "Einzahlschein/QR-Zahlteil", date)
  }
  if ["KONTOÜBERTRAG", "KONTOÜBERTRAG VON"].contains(label),
    regexFirst(following, #"^[A-Z0-9 -]{15,42}$"#) != nil
  {
    return ("DEPOSIT", "Übertrag aus Konto " + following, date)
  }
  if label.hasSuffix(" KONTOAUSZUG PAPIER") {
    return ("FEES", "Kontoführungsgebühr (Papier)", date)
  }
  if label.hasSuffix("KONTOFÜHRUNG") { return ("FEES", "Kontoführungsgebühr", date) }
  if let month = regexFirst(label, #"^GUTHABENGEBÜHR FÜR ([0-9]{2}\.[0-9]{4})$"#) {
    return ("FEES", "Guthabengebühr für " + month[1], date)
  }
  if label.hasPrefix("PREIS FÜR") { return ("FEES", "", date) }
  let periodDate = #"(?:\#(postfinanceDay)|[0-9]{6})"#
  if let interest = regexFirst(label, #"^ZINSABSCHLUSS (\#(periodDate)) ([-–]) (\#(periodDate))$"#)
  {
    let year = String(date.prefix(4))
    let from = try postfinancePeriodDate(interest[1], year: year)
    let to = try postfinancePeriodDate(interest[3], year: year)
    return ("INTEREST", "Zinsabschluss " + from + " " + interest[2] + " " + to, try importDate(to))
  }
  throw PortfolioIOError.invalid(
    "PostFinance: Kontoauszug enthält eine nicht zugeordnete Buchungsart")
}
