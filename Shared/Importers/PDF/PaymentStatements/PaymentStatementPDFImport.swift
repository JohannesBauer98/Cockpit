import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on the corresponding extractors in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

enum PaymentStatementBank: String {
  case swisscard = "Swisscard AECS GmbH"
  case estateGuru = "Estateguru"
  case advanzia = "Advanzia Bank S.A."
  case jtDirektbank = "J&T Direktbank / J&T BANKA"

  static func identify(_ raw: String) -> Self? {
    if raw.contains("Swisscard AECS GmbH"), raw.contains("Datum Transaktion Betrag in") {
      return .swisscard
    }
    if raw.contains("Estateguru OÜ"),
      raw.contains("Transaktionsbericht") || raw.contains("Transactions Report")
    {
      return .estateGuru
    }
    if raw.contains("Advanzia Bank S.A."),
      raw.contains("Kontoauszug Advanziakonto")
        || raw.contains("Rechnung Gebührenfrei Mastercard Gold")
    {
      return .advanzia
    }
    if raw.contains("J&T Direktbank"), raw.contains("Kontoauszug Nr.") { return .jtDirektbank }
    if raw.contains("J&T BANKA"), raw.contains("VÝPIS Z ÚČTU") { return .jtDirektbank }
    return nil
  }
}

func parsePaymentStatementPDF(_ raw: String, bank: PaymentStatementBank, context: ImportContext)
  -> ImportPreview
{
  var result = ImportPreview(source: bank.rawValue)
  let document = StatementPDFText(raw)
  do {
    switch bank {
    case .swisscard: try parseSwisscardStatement(document, context: context, result: &result)
    case .estateGuru: try parseEstateGuruStatement(document, context: context, result: &result)
    case .advanzia: try parseAdvanziaStatement(document, context: context, result: &result)
    case .jtDirektbank: try parseJTStatement(document, context: context, result: &result)
    }
  } catch {
    result = ImportPreview(source: bank.rawValue)
    result.errors = ["\(bank.rawValue): \(error.localizedDescription)"]
  }
  return result
}

private func parseJTStatement(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let number = #"[.\d]+,\d{2}"#
  if document.text.contains("VÝPIS Z ÚČTU") {
    let currency = try document.single(
      #"^Mena účtu: ([A-Z]{3})(?: [^\n]+)?$"#, label: "Kontowährung")[1]
    let day = #"\d{2}\. \d{2}\. \d{4}"#
    let value = #"[.\d ]+,\d{2}"#
    let rate = try document.optional(
      #"^Aktuálna úroková sadzba \(p\.a\.\): ([.,\d]+ %)$"#, label: "Zinssatz")
    let opening = try document.single(
      "^Počiatočný zostatok (\(value)) \(currency)$", label: "Anfangssaldo")[1]
    let closing = try document.single(
      "^Konečný zostatok (\(value)) \(currency)$", label: "Endsaldo")[1]
    let interest = try document.single(
      "^\(day) Vysporiadanie úroku vkladu (\(value))\\n(\(day))(?: [^\\n]+)?$",
      label: "Zinsgutschrift und Valuta")
    let tax = document.matches("^(\(day)) Daň z úrokov -(\(value))$")
    let removal = document.matches(
      "^\(day) Ukončenie vkladu [^\\n]+ -(\(value))\\n(\(day)) Banka protiúčtu: [^\\n]+$")
    guard tax.count <= 1, tax.count == document.matches("^\(day) Daň z úrokov [^\\n]+$").count,
      removal.count <= 1,
      removal.count == document.matches("^\(day) Ukončenie vkladu [^\\n]+$").count,
      tax.first.map({ $0[1] == interest[2] }) ?? true
    else { throw PortfolioIOError.invalid("Zinssteuer oder Festgeldauszahlung ist mehrdeutig.") }
    func amount(_ text: String) throws -> Decimal {
      try decimalValue(importNumber(text, locale: "de", precision: 2))
    }
    let taxValue = try tax.first.map { try amount($0[2]) } ?? 0
    let payment = try removal.first.map { try amount($0[1]) } ?? 0
    let net = try amount(interest[1]) - taxValue
    guard net >= 0, try amount(opening) + net - payment == amount(closing) else {
      throw PortfolioIOError.invalid(
        "Zinsen, Steuer und Auszahlung stimmen nicht mit dem Auszugssaldo überein.")
    }
    let units =
      tax.isEmpty
      ? []
      : [
        TransactionUnit(type: "TAX", amount: decimalString(taxValue), currency: currency)
      ]
    try appendImportTransaction(
      &result, context, type: "INTEREST",
      date: importDate(interest[2].replacingOccurrences(of: " ", with: "")),
      amount: decimalString(net), currency: currency, units: units,
      note: rate.map { "\($0) p.a." })
    if let row = removal.first {
      try appendImportTransaction(
        &result, context, type: "REMOVAL",
        date: importDate(row[2].replacingOccurrences(of: " ", with: "")),
        amount: decimalString(payment), currency: currency, note: "Ukončenie vkladu")
    }
    return
  }

  let headers = document.matches(#"^([A-Z]{3})-Konto Kontonummer (\S+)$"#)
  let years = Set(document.matches(#"^.*Kontoauszug Nr\. \d{1,2}/(\d{4})$"#).map { $0[1] })
  guard let header = headers.first, let year = years.first, years.count == 1,
    headers.allSatisfy({ $0[1] == header[1] && $0[2] == header[2] })
  else { throw PortfolioIOError.invalid("Kontonummer, Auszugsjahr oder Währung ist uneindeutig.") }
  let block = try document.single(
    "^alter Kontostand(?: vom \\d{2}\\.\\d{2}\\.\\d{4})? (\(number)) ([SH])\\n([\\s\\S]+?)"
      + "\\nneuer Kontostand vom \\d{2}\\.\\d{2}\\.\\d{4} (\(number)) ([SH])$",
    label: "Buchungen zwischen Anfangs- und Endsaldo")
  let table = StatementPDFText(block[3])
  let start = #"^(\d{2}\.\d{2}\.) \d{2}\.\d{2}\. "#
  let rows = table.matches(start + "([^\\n]+) (\(number)) ([SH])$")
  guard !rows.isEmpty, rows.count == table.matches(start + "[^\\n]+$").count else {
    throw PortfolioIOError.invalid("Der Kontoauszug enthält unvollständige Buchungszeilen.")
  }
  func signed(_ number: String, _ sign: String) throws -> Decimal {
    try decimalValue(importNumber(number, locale: "de", precision: 2)) * (sign == "S" ? -1 : 1)
  }
  var balance = try signed(block[1], block[2])
  var transfers: [StatementPayment] = []
  var interest: [StatementPayment] = []
  for row in rows {
    let amount = try signed(row[3], row[4])
    balance += amount
    let date = try importDate(row[1] + year)
    let label = row[2]
    if regexFirst(label, #"^Abschluss lt\. Anlage \d$"#) != nil, row[4] == "H" {
      interest.append(
        StatementPayment(type: "INTEREST", date: date, amount: decimalString(amount), note: nil))
    } else {
      let note: String
      switch label {
      case "Überweisungsgutschr.": note = "Überweisungsgutschrift"
      case "Dauerauftragsgutschr": note = "Dauerauftragsgutschrift"
      case "Überweisungsauftrag", "Spar/Fest/Termingeld", "Umbuchung": note = label
      default:
        throw PortfolioIOError.invalid(
          "Storno, separat belastete Steuer oder unbekannte Buchungsart.")
      }
      transfers.append(
        StatementPayment(
          type: row[4] == "S" ? "REMOVAL" : "DEPOSIT", date: date,
          amount: decimalString(abs(amount)), note: note))
    }
  }
  guard try balance == signed(block[4], block[5]) else {
    throw PortfolioIOError.invalid(
      "Die erkannten Buchungen stimmen nicht mit dem Auszugssaldo überein.")
  }
  for row in transfers + interest {
    try row.append(to: &result, context: context, currency: header[1])
  }
}

private func parseAdvanziaStatement(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let date = #"\d{2}\.\d{2}\.\d{4}"#
  let amount = #"-?[.\d]+,\d{2}"#
  let header = try document.single(
    #"^(Datum Beschreibung Ort Betrag |(?:Datum|Valutadatum Buchungstag) Beschreibung Betrag \()([A-Z]{3})\)?$"#,
    label: "Buchungstabelle und Kontowährung")
  let isCard = header[1] == "Datum Beschreibung Ort Betrag "
  let hasTwoDates = header[1].hasPrefix("Valutadatum")
  let currency = try importCurrency(header[2])
  let table = try document.single(
    #"^(?:"# + date + " )?ALTER SALDO (" + amount + #")\n([\s\S]+?)\n"#
      + date + " NEUER SALDO (" + amount + ")$", label: "Auszug mit Anfangs- und Endsaldo")
  let rowPattern =
    hasTwoDates
    ? "^\(date) (\(date)) (.+) (\(amount))$"
    : "^(\(date)) (.+) (\(amount))$"
  var ordered: [[StatementPayment]] = [[], [], []]
  var delta = Decimal.zero
  for line in table[2].components(separatedBy: "\n") where !line.isEmpty {
    guard let row = regexFirst(line, rowPattern) else {
      throw PortfolioIOError.invalid("Die Buchungstabelle enthält eine unvollständige Zeile.")
    }
    let value = try importNumber(row[3], locale: "de", precision: 2)
    let negative = value.hasPrefix("-")
    let type: String
    let group: Int
    let note: String?
    delta += decimalValue(value)
    if isCard {
      switch row[2] {
      case "EINZAHLUNG": (type, group, note) = (negative ? "DEPOSIT" : "REMOVAL", 0, nil)
      case "SOLLZINSEN": (type, group, note) = (negative ? "INTEREST" : "INTEREST_CHARGE", 1, nil)
      default: (type, group, note) = (negative ? "DEPOSIT" : "REMOVAL", 2, row[2])
      }
    } else {
      switch (row[2], negative) {
      case ("ZINSERTRAG", false): (type, group, note) = ("INTEREST", 0, nil)
      case ("EINZAHLUNG", false): (type, group, note) = ("DEPOSIT", 1, nil)
      case ("AUSZAHLUNG", true): (type, group, note) = ("REMOVAL", 2, nil)
      default:
        throw PortfolioIOError.invalid(
          "Buchungsart oder Vorzeichen im Tagesgeldauszug ist unbekannt.")
      }
    }
    ordered[group].append(
      try StatementPayment(
        type: type, date: importDate(row[1]),
        amount: absolute(value), note: note))
  }
  let opening = try decimalValue(importNumber(table[1], locale: "de", precision: 2))
  let closing = try decimalValue(importNumber(table[3], locale: "de", precision: 2))
  let entries = ordered.flatMap { $0 }
  guard !entries.isEmpty, opening + delta == closing else {
    throw PortfolioIOError.invalid("Anfangssaldo, Buchungen und Endsaldo stimmen nicht überein.")
  }
  for entry in entries {
    try entry.append(to: &result, context: context, currency: currency)
  }
}

private struct StatementPayment {
  let type: String
  let date: String
  let amount: String
  var note: String?

  func append(to result: inout ImportPreview, context: ImportContext, currency: String) throws {
    try appendImportTransaction(
      &result, context, type: type, date: date,
      amount: amount, currency: currency, note: note)
  }
}

private func parseSwisscardStatement(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let header = try document.single(
    #"^Datum Transaktion Betrag in ([A-Z]{3})$"#, label: "Auszugswährung")
  let currency = try importCurrency(header[1])
  let blocks = try document.single(
    #"^Ihre Zahlungen\n([\s\S]*?)\nNeue Transaktionen\n([\s\S]+?)\nTotal neue Transaktionen (-?[.'’\d]+)$"#,
    label: "Zahlungen und neue Transaktionen")
  let rowPattern = #"^(\d{2}\.\d{2}\.\d{4}) (\S.*?) (-?[.'’\d]+)$"#
  func number(_ text: String) throws -> String {
    try importNumber(text.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: 2)
  }
  let payments = StatementPDFText(blocks[1])
  let rows = payments.matches(rowPattern)
  guard rows.count == payments.matches(#"^\d{2}\.\d{2}\.\d{4} [^\n]*$"#).count else {
    throw PortfolioIOError.invalid("Unvollständige Zahlungszeile.")
  }
  for row in rows {
    let amount = try number(row[3])
    try StatementPayment(
      type: amount.hasPrefix("-") ? "REMOVAL" : "DEPOSIT",
      date: importDate(row[1]), amount: absolute(amount), note: nil
    )
    .append(to: &result, context: context, currency: currency)
  }

  var charges: [StatementPayment] = []
  var fees: [StatementPayment] = []
  var canAttachForex = false
  var total = Decimal.zero
  for line in blocks[2].components(separatedBy: "\n") {
    if let row = regexFirst(line, rowPattern) {
      let amount = try number(row[3])
      total += decimalValue(amount)
      let isCredit = amount.hasPrefix("-")
      let date = try importDate(row[1])
      if regexFirst(row[2], #"^GEB.HR "#) != nil {
        fees.append(
          StatementPayment(
            type: isCredit ? "FEES_REFUND" : "FEES", date: date,
            amount: absolute(amount), note: row[2]))
        canAttachForex = false
      } else {
        charges.append(
          StatementPayment(
            type: isCredit ? "DEPOSIT" : "REMOVAL", date: date,
            amount: absolute(amount), note: row[2]))
        canAttachForex = true
      }
    } else if let fx = regexFirst(line, #"^([A-Z]{3}) (-?[.'’\d]+), Kurs: ([.'’\d]+), .+$"#) {
      guard canAttachForex, let note = charges.last?.note, fx[1] != currency,
        try decimalValue(importNumber(fx[3], locale: "en")) > 0
      else {
        throw PortfolioIOError.invalid(
          "Wechselkurszeile kann keiner Kartenzahlung zugeordnet werden.")
      }
      charges[charges.index(before: charges.endIndex)].note =
        "\(note) - \(fx[1]) \(fx[2]) (Kurs \(fx[3]))"
      canAttachForex = false
    } else if regexFirst(line, #"^\d{2}\.\d{2}\.\d{4}\b"#) != nil || line.contains(", Kurs:") {
      throw PortfolioIOError.invalid("Unvollständige Karten- oder Wechselkurszeile.")
    }
  }
  guard try total == decimalValue(number(blocks[3])),
    !charges.isEmpty || !fees.isEmpty || !rows.isEmpty
  else {
    throw PortfolioIOError.invalid("Neue Kartenumsätze stimmen nicht mit der Auszugssumme überein.")
  }
  for payment in charges + fees {
    try payment.append(to: &result, context: context, currency: currency)
  }
}

private func parseEstateGuruStatement(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let title = try document.single(
    #"^(Transaktionsbericht|Transactions Report)$"#, label: "Berichtstitel")[1]
  let locale = title == "Transaktionsbericht" ? "de" : "en"
  let date = #"\d{2}\.\d{2}\.\d{4}"#
  let time = #"\d{2}:\d{2}"#
  let start = "^(\(date)), \(time) \(date), \(time) "
  let creditLabels = [
    "Einzahlung Genehmigt", "Deposit Approved", "Principal Approved", "Secondary Market Approved",
    "Hauptbetrag Genehmigt", "Zweitmarkt Genehmigt", "Investition Aufgehoben", "Cashback Genehmigt",
  ]
  let debitLabels = [
    "Auszahlung Genehmigt", "Investment Approved", "Withdrawal Approved", "Investition Approved",
    "Investition Genehmigt", "Investition Ausstehend", "Investition Abgebrochen",
  ]
  let interestLabels = [
    "Zins", "Strafe", "Entschädigung", "Interest", "Indemnity", "Secondary Market Profit",
    "Gewinn auf dem Zweitmarkt", "Penalty",
  ]
  let feeLabels = [
    "Vermögensverwaltungsgebühr", "AUM fee", "Withdraw fee", "Sale fee", "Abhebegebühr",
    "Verkaufsgebühr",
  ]
  let groups = [
    ("DEPOSIT", creditLabels, false, false), ("REMOVAL", debitLabels, true, false),
    ("INTEREST", interestLabels, false, true), ("FEES", feeLabels, true, true),
  ]
  var net = Decimal.zero
  var count = 0
  for (type, labels, isDebit, hasNote) in groups {
    let label =
      "(" + labels.joined(separator: "|") + ")" + (hasNote ? " (?:Genehmigt|Approved)" : "")
    let amount = isDebit ? #"\(€ -([.,\d]+)\)"# : #"€ ([.,\d]+)"#
    let rows = document.matches(start + label + #" (?:[^\n]+ )?"# + amount + #" € [.,\d]+$"#)
    for row in rows {
      let value = try importNumber(row[3], locale: locale, precision: 2)
      let note = hasNote ? (row[2] == "AUM fee" ? "AUM" : row[2]) : nil
      try StatementPayment(type: type, date: importDate(row[1]), amount: value, note: note)
        .append(to: &result, context: context, currency: "EUR")
      net += decimalValue(value) * (isDebit ? -1 : 1)
    }
    count += rows.count
  }
  guard count > 0, count == document.matches("^\(date), \(time) [^\\n]+$").count else {
    throw PortfolioIOError.invalid(
      "Unbekannte oder unvollständige Zahlungszeile im Transaktionsbericht.")
  }
  let opening = try document.single(
    #"^(?:Anfangssaldo|Opening balance) € (-?[.,\d]+)$"#, label: "Anfangssaldo")[1]
  let closing = try document.single(
    #"^(?:Endsaldo|Closing balance) € (-?[.,\d]+)$"#, label: "Endsaldo")[1]
  let openingValue = try decimalValue(importNumber(opening, locale: locale, precision: 2))
  let closingValue = try decimalValue(importNumber(closing, locale: locale, precision: 2))
  if openingValue + net != closingValue {
    result.warnings.append(
      "Die sichtbaren Buchungen erklären den gedruckten Saldo nicht vollständig. Prüfe, ob alle Auszugsseiten vorliegen."
    )
  }
}
