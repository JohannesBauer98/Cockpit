import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on the corresponding extractors in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

enum ContractNoteBank: String {
  case radicant = "Basellandschaftliche Kantonalbank (Radicant)"
  case stakeshop = "Stakeshop Pty Ltd"
  case selfWealth = "SelfWealth"
  case ajBell = "AJ Bell Securities Limited"
  case computershare = "Computershare Trust Company, N.A."
  case vzDepotbank = "VZ Depotbank AG"
  case vBank = "V-Bank AG"
  case sydbank = "Sydbank A/S"

  static func identify(_ raw: String) -> Self? {
    if raw.contains("radicant bank ag"), raw.contains("Börsenabrechnung") { return .radicant }
    if raw.contains("Stakeshop Pty Ltd"), raw.contains("CONFIRMATION NUMBER") { return .stakeshop }
    if raw.localizedCaseInsensitiveContains("www.selfwealth.com.au") { return .selfWealth }
    if raw.contains("AJ Bell Securities Limited"), raw.contains("CONTRACT NOTE") { return .ajBell }
    if raw.contains("Computershare Trust Company"), raw.contains("Plan Statement") {
      return .computershare
    }
    if raw.contains("VZ Depotbank AG"),
      raw.contains("Börsenabrechnung") || raw.contains("Zahlbar Datum:")
    {
      return .vzDepotbank
    }
    if raw.contains("V-Bank AG"), raw.contains("Ausmachender Betrag") { return .vBank }
    if raw.contains("Sydbank A/S"),
      raw.contains("Fondsafregning") || raw.contains("Udbytte-meddelelse")
    {
      return .sydbank
    }
    return nil
  }
}

func parseContractNotePDF(_ raw: String, bank: ContractNoteBank, context: ImportContext)
  -> ImportPreview
{
  let document = StatementPDFText(raw)
  var result = ImportPreview(source: bank.rawValue)
  do {
    switch bank {
    case .radicant: try parseRadicantContract(document, context: context, result: &result)
    case .stakeshop: try parseStakeContract(document, context: context, result: &result)
    case .selfWealth: try parseSelfWealthContract(document, context: context, result: &result)
    case .ajBell: try parseAJBellContract(document, context: context, result: &result)
    case .computershare: try parseComputersharePlan(document, context: context, result: &result)
    case .vzDepotbank: try parseVZDepotbankContract(document, context: context, result: &result)
    case .vBank: try parseVBankContract(document, context: context, result: &result)
    case .sydbank: try parseSydbankContract(document, context: context, result: &result)
    }
  } catch {
    result = ImportPreview(source: bank.rawValue)
    result.errors = ["\(bank.rawValue): \(error.localizedDescription)"]
  }
  return result
}

private func parseSydbankContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let value = #"[.,\d]+"#
  let currency = "DKK"
  let isin = try document.single(#"^ISIN-kode:? ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, label: "ISIN")[1]
  let isDividend = !document.matches(#"^Udbytte-meddelelse$"#).isEmpty
  let type: String
  let date: String
  let name: String
  let gross: String
  let net: String
  let shares: String
  var units: [TransactionUnit] = []
  if isDividend {
    type = "DIVIDENDS"
    let position = try document.single(
      #"^Valørdato Værdipapir Afkasttype Afkast\n\d{2}\.\d{2}\.\d{4} \d+ ([^\n]+)\nISIN-kode: "#,
      label: "Wertpapierzeile")
    let holding = try document.single(
      "^Beholdning (\(value)) Stk\\. Udbytte (\(value))$", label: "Bestand und Brutto")
    let payment = try document.single(
      "^Afkast i alt kr\\. (\(value)) indsættes den (\\d{2}\\.\\d{2}\\.\\d{4}) på konto [^\\n]+$",
      label: "Ertrag und Gutschriftstag")
    let tax = try document.optional("^- Skat \(value) % (\(value))$", label: "Quellensteuer")
    if let tax {
      units.append(
        TransactionUnit(
          type: "TAX", amount: try importNumber(tax, locale: "de", precision: 2), currency: currency
        ))
    } else if !document.matches(#"^- Skat\b[^\n]*$"#).isEmpty {
      throw PortfolioIOError.invalid("Steuerzeile ist unvollständig.")
    }
    name = position[1]
    date = try importDate(payment[2])
    shares = try importNumber(holding[1], locale: "de")
    gross = try importNumber(holding[2], locale: "de", precision: 2)
    net = try importNumber(payment[1], locale: "de", precision: 2)
  } else {
    let order = try document.single(
      #"^Du har den (\d{2})\.(\d{2})\.(\d{2}) kl\. (\d{2}:\d{2}:\d{2}) \(UTC: [^)]+\) (købt|solgt): ([^,\n]+)(?:,[^\n]*)?$"#,
      label: "Handelsrichtung und Handelstag")
    let position = try document.single(
      "^Antal stk Fondskurs Kursværdi\\n(\(value)) \(value) (\(value))$",
      label: "Stückzahl und Kurswert")
    let charge = try document.single(
      "^Kurtage\\n(?:Minimum|\(value) % af \(value)) (\(value))-?\\n\\(Handelsomkostninger i alt DKK (\(value))\\)$",
      label: "Courtage in DKK")
    let payment = try document.single("^I alt\\nDKK (\(value))$", label: "Netto in DKK")
    type = order[5] == "købt" ? "BUY" : "SELL"
    name = order[6].trimmingCharacters(in: .whitespaces)
    date = try importDate("20\(order[3])-\(order[2])-\(order[1])T\(order[4])")
    shares = try importNumber(position[1], locale: "de")
    gross = try importNumber(position[2], locale: "de", precision: 2)
    net = try importNumber(payment[1], locale: "de", precision: 2)
    let fee = try importNumber(charge[1], locale: "de", precision: 2)
    guard try fee == importNumber(charge[2], locale: "de", precision: 2) else {
      throw PortfolioIOError.invalid("Courtage und Gesamtkosten stimmen nicht überein.")
    }
    units.append(TransactionUnit(type: "FEE", amount: fee, currency: currency))
  }
  try reconcileContract(type: type, gross: gross, net: net, fees: units)
  guard decimalValue(shares) > 0 else {
    throw PortfolioIOError.invalid("Stückzahl muss positiv sein.")
  }
  let security = try contractSecurity(
    name, isin: isin, currency: currency,
    context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type, date: date, amount: net,
    currency: currency, shares: shares, securityID: security.id, units: units)
}

private func parseVBankContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let firstPage = try document.single(
    #"^((?:Kauf|Verkauf)(?: \((?:Zeichnung|Rücknahme)\))?|Erträgnisabrechnung)\n([\s\S]+?)\nDer Abrechnungsbetrag wird mit Valuta [^\n]+$"#,
    label: "Abrechnungsteil bis zum Valutahinweis")
  let body = StatementPDFText(firstPage[2])
  let title = firstPage[1]
  let type = title.hasPrefix("Kauf") ? "BUY" : title.hasPrefix("Verkauf") ? "SELL" : "DIVIDENDS"
  let isDividend = type == "DIVIDENDS"
  let datePattern = #"\d{2}\.\d{2}\.\d{4}"#
  let valuePattern = #"[.,\d]+"#
  let name = try body.single(#"^Wertpapierbezeichnung (\S.*)$"#, label: "Wertpapierbezeichnung")[1]
  let isin = try body.single(#"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, label: "ISIN")[1]
  let wkn = try body.single(#"^WKN ([A-Z0-9]{6})$"#, label: "WKN")[1]
  let position = try body.single("^Nominal ?/ ?Stück (\(valuePattern)) ST$", label: "Stückzahl")[1]
  let shares = try importNumber(position, locale: "de")
  guard decimalValue(shares) > 0 else {
    throw PortfolioIOError.invalid("Stückzahl muss positiv sein.")
  }
  let net = try body.single(
    "^Ausmachender Betrag ([A-Z]{3}) (- )?(\(valuePattern))$", label: "Abrechnungsbetrag")
  guard (net[2] == "- ") == (type == "BUY") else {
    throw PortfolioIOError.invalid("Vorzeichen des Abrechnungsbetrags ist widersprüchlich.")
  }
  let currency = net[1]
  let amount = try importNumber(net[3], locale: "de", precision: 2)
  let date: String
  let securityCurrency: String
  let gross: String
  var exDate: String?
  var units: [TransactionUnit] = []
  var forexRate: Decimal?
  if isDividend {
    let dividend = try body.single(
      "^Ausschüttung ([A-Z]{3}) (\(valuePattern)) pro Anteil$", label: "Ertrag pro Anteil")
    securityCurrency = try body.single(#"^Währung ([A-Z]{3})$"#, label: "Wertpapierwährung")[1]
    guard dividend[1] == currency, securityCurrency == currency else {
      throw PortfolioIOError.invalid(
        "Ausschüttung in Fremdwährung ist nicht eindeutig abrechenbar.")
    }
    let price = try decimalValue(importNumber(dividend[2], locale: "de"))
    gross = decimalString(rounded(price * decimalValue(shares)))
    date = try importDate(body.single("^Zahlungstag (\(datePattern))$", label: "Zahlungstag")[1])
    exDate = try body.optional("^Ex-Tag (\(datePattern))$", label: "Ex-Tag").map {
      try importDate($0)
    }
  } else {
    let execution = try body.single(
      "^Handelstag / Zeit (\(datePattern) \\d{2}:\\d{2}:\\d{2})$", label: "Handelszeit")
    date = try importDate(execution[1])
    securityCurrency = try body.single("^Kurs ([A-Z]{3}) \(valuePattern)$", label: "Kurswährung")[1]
    let printed = try body.single(
      "^Kurswert ([A-Z]{3}) (- )?(\(valuePattern))$", label: "Kurswert")
    guard printed[1] == securityCurrency, (printed[2] == "- ") == (type == "BUY") else {
      throw PortfolioIOError.invalid("Kurswert und Handelsrichtung widersprechen sich.")
    }
    let foreignGross = try importNumber(printed[3], locale: "de", precision: 2)
    if securityCurrency == currency {
      guard body.matches(#"^Devisenkurs [^\n]+$"#).isEmpty else {
        throw PortfolioIOError.invalid("Unerwarteter Devisenkurs bei gleicher Währung.")
      }
      gross = foreignGross
    } else {
      let quote = try body.single(
        "^Devisenkurs ([A-Z]{3})/([A-Z]{3}) (\(valuePattern))$", label: "Devisenkurs")
      let directRate = try decimalValue(importNumber(quote[3], locale: "de"))
      guard quote[1] == currency, quote[2] == securityCurrency, directRate > 0 else {
        throw PortfolioIOError.invalid("Devisenkurs passt nicht zu Kurs- und Kontowährung.")
      }
      let rate = rounded(1 / directRate, scale: 10)
      forexRate = rate
      gross = decimalString(rounded(decimalValue(foreignGross) * rate))
      units.append(
        TransactionUnit(
          type: "GROSS_VALUE", amount: gross, currency: currency,
          forexAmount: foreignGross, forexCurrency: securityCurrency,
          exchangeRate: decimalString(rate)))
    }
  }

  let taxes = ["Kapitalertrags?steuer", "Solidaritätszuschlag", "Kirchensteuer"]
  let fees = ["Bank-Provision", "Abwicklungsgebühren", "Spesen", "Gebühren", "Courtage"]
  for (unitType, labels) in [("TAX", taxes), ("FEE", fees)] {
    for label in labels {
      let rows = body.matches("^\(label) (?:\\* )?([A-Z]{3}) (- ?)?(\(valuePattern))$")
      guard rows.count <= 1, rows.count == body.matches("^\(label) [^\\n]+$").count else {
        throw PortfolioIOError.invalid("Gebühren- oder Steuerzeile ist mehrdeutig.")
      }
      guard let row = rows.first else { continue }
      let value = try importNumber(row[3], locale: "de", precision: 2)
      guard !row[2].isEmpty || value == "0" else {
        throw PortfolioIOError.invalid("Steuer- oder Gebührenrichtung ist nicht belegt.")
      }
      if row[2].isEmpty { continue }
      if row[1] == currency {
        units.append(TransactionUnit(type: unitType, amount: value, currency: currency))
      } else {
        guard row[1] == securityCurrency, let rate = forexRate else {
          throw PortfolioIOError.invalid("Umrechnung der Steuer oder Gebühr fehlt.")
        }
        units.append(
          TransactionUnit(
            type: unitType, amount: decimalString(rounded(decimalValue(value) * rate)),
            currency: currency, forexAmount: value, forexCurrency: row[1],
            exchangeRate: decimalString(rate)))
      }
    }
  }
  try reconcileContract(
    type: type, gross: gross, net: amount, fees: units.filter { $0.type != "GROSS_VALUE" })
  let security = try contractSecurity(
    name, isin: isin, code: wkn, currency: securityCurrency,
    context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type, date: date, amount: amount,
    currency: currency, shares: shares, securityID: security.id, units: units)
  if let exDate {
    result.transactions[result.transactions.index(before: result.transactions.endIndex)].exDate =
      exDate
  }
}

private func parseVZDepotbankContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let title = try document.single(
    #"^(Börsenabrechnung - Kauf|Börsenabrechnung - Emission|Dividende|Ausschüttung)$"#,
    label: "Belegart")[1]
  let isTrade = title.hasPrefix("Börsenabrechnung")
  let identifier = try document.single(
    #"^Valor: ([A-Z0-9]{5,9})\nISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#,
    label: "ISIN und Valor")
  let datePattern = #"\d{2}\.\d{2}\.\d{4}"#
  let amountPattern = #"[.'\d]+"#
  let signs = isTrade ? "-" : ""
  let gross = try document.single(
    "^\(isTrade ? "Total Kurswert" : "Brutto") CHF \(signs)(\(amountPattern))$",
    label: "Brutto in CHF")[1]
  let net = try document.single("^Netto CHF \(signs)(\(amountPattern))$", label: "Netto in CHF")[1]
  let amount = try contractValue(net)
  let taxLines = [#"Eidg\. Umsatz Stempel"#, #"Verrechnungssteuer [.'\d]+%"#]
  let feeLines = ["Börsengebühren", #"Courtage \*"#]
  var units: [TransactionUnit] = []
  for (type, labels) in [("TAX", taxLines), ("FEE", feeLines)] {
    for label in labels {
      let rows = document.matches("^\(label) ([A-Z]{3}) -(\(amountPattern))$")
      guard rows.count <= 1, rows.count == document.matches("^\(label) [^\\n]+$").count else {
        throw PortfolioIOError.invalid("Abzug ist unvollständig oder mehrdeutig.")
      }
      if let row = rows.first {
        guard row[1] == "CHF" else { throw PortfolioIOError.invalid("Abzug in Fremdwährung.") }
        units.append(
          TransactionUnit(type: type, amount: try contractValue(row[2]), currency: "CHF"))
      }
    }
  }
  let type = isTrade ? "BUY" : "DIVIDENDS"
  try reconcileContract(type: type, gross: contractValue(gross), net: amount, fees: units)

  let name: String
  let shares: String
  let date: String
  let note: String
  var exDate: String?
  if isTrade {
    let details = try document.single(
      "^Wir haben für Sie am (\(datePattern)) (gekauft|gezeichnet)\\.\\n(\(amountPattern)) ([^\\n]+)\\n([^\\n]+)\\nValor: ",
      label: "Kaufdaten")
    let fill = try document.single(
      #"^Ausführung Menge Preis Kurswert\n(\d{2}:\d{2}:\d{2}) ([.'\d]+) [.'\d]+ CHF -([.'\d]+)$"#,
      label: "Einzelausführung in CHF")
    shares = try contractValue(details[3], precision: 8)
    guard try contractValue(fill[2], precision: 8) == shares,
      try contractValue(fill[3]) == contractValue(gross),
      (title.hasSuffix("Emission")) == (details[2] == "gezeichnet")
    else { throw PortfolioIOError.invalid("Ausführung widerspricht dem Kaufbeleg.") }
    name = "\(details[5]) \(details[4])"
    date = try importDate("\(details[1]) \(fill[1])")
    note = try document.single(#"^(Auftragsnummer \S.*)$"#, label: "Auftragsnummer")[1]
  } else {
    let details = try document.single(
      "^([^\\n]+) Ex Datum: (\(datePattern))\\n([^\\n]+) Zahlbar Datum: (\(datePattern))\\nValor: ",
      label: "Ausschüttungsdaten")
    let holding = try document.single(
      #"^Bestand: ([.'\d]+) zu CHF [.'\d]+$"#, label: "Anzahl Anteile")[1]
    name = "\(details[3]) \(details[1])"
    shares = try contractValue(holding, precision: 8)
    date = try importDate(details[4])
    exDate = try importDate(details[2])
    note = try document.single(#"^.* (Referenz \S+/\d+) \S.*$"#, label: "Referenz")[1]
  }
  let security = try contractSecurity(
    name, isin: identifier[2], code: identifier[1],
    currency: "CHF", context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type, date: date, amount: amount,
    currency: "CHF", shares: shares, securityID: security.id,
    units: units, note: note)
  if let exDate {
    result.transactions[result.transactions.index(before: result.transactions.endIndex)].exDate =
      exDate
  }
}

private func contractValue(_ value: String, precision: Int = 2) throws -> String {
  try importNumber(value, locale: "en", precision: precision)
}

private func contractFee(_ value: String, currency: String) throws -> [TransactionUnit] {
  let amount = try contractValue(value)
  return [TransactionUnit(type: "FEE", amount: amount, currency: currency)]
}

private func reconcileContract(
  type: String, gross: String, net: String, fees: [TransactionUnit]
) throws {
  let fee = fees.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let signedFee = type == "BUY" ? fee : -fee
  guard decimalValue(gross) > 0, decimalValue(net) > 0,
    decimalValue(gross) + signedFee == decimalValue(net)
  else {
    throw PortfolioIOError.invalid("Brutto, Netto und Gebühren stimmen nicht überein.")
  }
}

private func contractEnglishDate(_ date: String) throws -> String {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = TimeZone(secondsFromGMT: 0)
  formatter.dateFormat = "d MMM yyyy"
  formatter.isLenient = false
  guard let value = formatter.date(from: date),
    formatter.string(from: value) == date || "0" + formatter.string(from: value) == date
  else { throw PortfolioIOError.invalid("Ungültiges englisches Belegdatum: \(date)") }
  formatter.dateFormat = "yyyy-MM-dd"
  return try importDate(formatter.string(from: value))
}

func contractSecurity(
  _ name: String, isin: String? = nil, code: String? = nil, ticker: String? = nil,
  currency: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  // PP also uses the WKN field for Valor, SEDOL, and CUSIP. The corresponding
  // statement rule validates each format.
  let securities = context.existingSecurities + result.securities
  let matches = securities.filter {
    (isin != nil && $0.isin == isin) || (code != nil && $0.wkn == code)
      || (ticker != nil && $0.ticker == ticker)
  }
  let active = matches.filter { $0.retired != true }
  let candidates = active.isEmpty ? matches : active
  if let security = candidates.first {
    guard candidates.count == 1, security.currency == currency,
      isin == nil || security.isin == nil || security.isin == isin,
      code == nil || security.wkn == nil || security.wkn == code,
      ticker == nil || security.ticker == nil || security.ticker == ticker
    else { throw PortfolioIOError.invalid("Wertpapierkennungen oder Währung sind mehrdeutig.") }
    return security
  }
  let security = Security(
    id: UUID().uuidString.lowercased(), name: name, currency: currency,
    isin: isin, wkn: code, ticker: ticker, feed: "MANUAL")
  result.securities.append(security)
  return security
}

private func parseRadicantContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let title = try document.single(
    #"^Börsenabrechnung - (?:Zeichnung |Rücknahme )?(Kauf|Verkauf)$"#, label: "Börsenabrechnung")
  let type = title[1] == "Kauf" ? "BUY" : "SELL"
  let instrument = try document.single(
    #"^Wir haben für Sie am (\d{2}\.\d{2}\.\d{4}) (gekauft|gezeichnet|verkauft)\.\n([.'\d]+) [^\n]+\n([^\n]+)\n([^\n]+)\nValor: ([A-Z0-9]{5,9})\nISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#,
    label: "Wertpapierblock")
  let table = try document.single(#"^Menge/Nominal[^\n]*\n([.'\d]+) [.'\d]+$"#, label: "Stückzahl")
  let gross = try document.single(#"^Total Kurswert CHF (-?)([.'\d]+)$"#, label: "Kurswert in CHF")
  let net = try document.single(#"^Netto CHF (-?)([.'\d]+)$"#, label: "Netto in CHF")
  let note = try document.single(#"^(Auftragsnummer \S.*)$"#, label: "Auftragsnummer")[1]
  let sign = type == "BUY" ? "-" : ""
  let shares = try contractValue(table[1], precision: 8)
  guard try contractValue(instrument[3], precision: 8) == shares,
    (instrument[2] == "verkauft") == (type == "SELL"),
    gross[1] == sign, net[1] == sign
  else {
    throw PortfolioIOError.invalid("Stückzahl oder Handelsrichtung widerspricht der Abrechnung.")
  }
  let amount = try contractValue(net[2])
  try reconcileContract(type: type, gross: contractValue(gross[2]), net: amount, fees: [])
  let security = try contractSecurity(
    "\(instrument[4]) \(instrument[5])", isin: instrument[7],
    code: instrument[6], currency: "CHF", context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type, date: importDate(instrument[1]),
    amount: amount, currency: "CHF", shares: shares, securityID: security.id, note: note)
}

private func parseStakeContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let type = try document.single(#"^(BUY|SELL) CONFIRMATION$"#, label: "Handelsbestätigung")[1]
  let ticker = try document.single(
    #"^EFFECTIVE PRICE \$[.,\d]+ TICKER ([A-Z0-9]{1,6})\.ASX$"#, label: "ASX-Ticker")[1]
  let shares = try document.single(#"^QUANTITY ([.,\d]+)$"#, label: "Stückzahl")[1]
  let order = try document.single(
    #"^VALUE A\$([.,\d]+) EXECUTION DATE (\d{2})-(\d{2})-(\d{4})$"#,
    label: "Kurswert und Handelstag")
  let note = try document.single(
    #"^CONFIRMATION NUMBER (\S+) PID \d+$"#, label: "Bestätigungsnummer")[1]
  let fee = try document.single(#"^BROKERAGE & GST A\$([.,\d]+) SIDE (BUY|SELL)$"#, label: "Gebühr")
  let net = try document.single(
    #"^AMOUNT DUE & PAYABLE A\$([.,\d]+) Funds have already been (deducted from|added to) [^\n]+$"#,
    label: "Abrechnungsbetrag")
  guard type == fee[2], (type == "BUY") == (net[2] == "deducted from") else {
    throw PortfolioIOError.invalid("Handelsrichtung widerspricht dem Abrechnungsbetrag.")
  }
  let units = try contractFee(fee[1], currency: "AUD")
  let amount = try contractValue(net[1])
  try reconcileContract(type: type, gross: contractValue(order[1]), net: amount, fees: units)
  let security = try contractSecurity(
    ticker, ticker: ticker, currency: "AUD", context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type, date: importDate("\(order[4])-\(order[3])-\(order[2])"),
    amount: amount, currency: "AUD", shares: contractValue(shares, precision: 8),
    securityID: security.id, units: units, note: note)
}

private func parseSelfWealthContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let type = try document.single(#"^(Buy|Sell) Confirmation$"#, label: "Handelsbestätigung")[1]
    .uppercased()
  let direction = try document.single(
    #"^WE HAVE (BOUGHT|SOLD) ON YOUR ACCOUNT$"#, label: "Handelsrichtung")[1]
  let position = try document.single(
    #"^Quantity Security Code Security Description [^\n]+\n([.,\d]+) ([A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?) ([^\n]+) [.,\d]+ \$([.,\d]+) AUD$"#,
    label: "Australische Wertpapierposition")
  let note = try document.single(#"^[^\n]+ Reference No: (\S.*)$"#, label: "Auftragsreferenz")[1]
  let date = try document.single(
    #"^[^\n]+ Trade Date: (\d{1,2} [A-Za-z]{3} \d{4})$"#, label: "Handelstag")[1]
  let net = try document.single(
    #"^(?:Net Value|Total Amount Payable) \$([.,\d]+) AUD$"#, label: "Abrechnungsbetrag")[1]
  guard (type == "BUY") == (direction == "BOUGHT"),
    document.matches(#"^[.,\d]+ [A-Z0-9.]+ [^\n]+ \$[.,\d]+ [A-Z]{3}$"#).count == 1
  else {
    throw PortfolioIOError.invalid("Handelsrichtung oder Anzahl der Positionen ist uneindeutig.")
  }
  var units: [TransactionUnit] = []
  for label in ["Brokerage", "Misc Fees & Charges", "Adviser Fee"] {
    let rows = document.matches("^\(label)\\*? [^\\n]+$")
    guard rows.count <= 1 else { throw PortfolioIOError.invalid("Gebührenzeile ist mehrdeutig.") }
    if let row = rows.first {
      guard let fee = regexFirst(row[0], #"\$([.,\d]+) AUD$"#) else {
        throw PortfolioIOError.invalid("Gebührenwährung oder Betrag ist unklar.")
      }
      if row[0].hasPrefix(label + "* ") {
        units += try contractFee(fee[1], currency: "AUD")
      } else if try contractValue(fee[1]) != "0" {
        throw PortfolioIOError.invalid("Unbekanntes Gebührenformat mit einem Betrag größer null.")
      }
    }
  }
  let amount = try contractValue(net)
  try reconcileContract(type: type, gross: contractValue(position[4]), net: amount, fees: units)
  let security = try contractSecurity(
    position[3], ticker: position[2], currency: "AUD", context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type, date: contractEnglishDate(date),
    amount: amount, currency: "AUD", shares: contractValue(position[1], precision: 8),
    securityID: security.id, units: units, note: note)
}

private func parseAJBellContract(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let order = try document.single(
    #"^(\d{2})/(\d{2})/(\d{2}) (\d{2})\.(\d{2}) \d{2}/\d{2}/\d{2} (Bought|Sold) ([A-Z0-9]{7}) (\w+)$"#,
    label: "Handelsdaten und SEDOL")
  let instrument = try document.single(
    #"^We have (bought|sold) for you as agent\n([^\n]+)\n(?:((?!Venue )[^\n]+)\n)?Venue Quantity Price Consideration\n\S+ ([.,\d]+) [.,\d]+ ([.,\d]+) GBP$"#,
    label: "Britische Wertpapierposition")
  let net = try document.single(
    #"^Total (debit|credit) ([.,\d]+) GBP$"#, label: "Abrechnungsbetrag")
  let fee = try document.single(#"^Dealing charge ([.,\d]+) GBP$"#, label: "Ordergebühr")[1]
  let type = order[6] == "Bought" ? "BUY" : "SELL"
  guard order[6].lowercased() == instrument[1], (type == "BUY") == (net[1] == "debit") else {
    throw PortfolioIOError.invalid("Handelsrichtung widerspricht der Abrechnung.")
  }
  let units = try contractFee(fee, currency: "GBP")
  let amount = try contractValue(net[2])
  try reconcileContract(type: type, gross: contractValue(instrument[5]), net: amount, fees: units)
  let name = [instrument[2], instrument[3]].filter { !$0.isEmpty }.joined(separator: " ")
  let security = try contractSecurity(
    name, code: order[7], currency: "GBP", context: context, result: &result)
  try appendImportTransaction(
    &result, context, type: type,
    date: importDate("20\(order[3])-\(order[2])-\(order[1])T\(order[4]):\(order[5])"),
    amount: amount, currency: "GBP", shares: contractValue(instrument[4], precision: 8),
    securityID: security.id, units: units, note: "Ref. No. \(order[8])")
}

private func parseComputersharePlan(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let header = try document.single(
    #"^([A-Z0-9.]{1,12})\n([A-Z0-9]{9})\n[^\n]+ Plan Statement\n\d{2} [A-Za-z]{3} \d{4}\n\d{2} [A-Za-z]{3} \d{4}\n\d{2} [A-Za-z]{3} \d{4} \d{2} [A-Za-z]{3} \d{4}$"#,
    label: "Ticker und CUSIP des Belegkopfs")
  let security = try contractSecurity(
    header[1], code: header[2], ticker: header[1], currency: "USD",
    context: context, result: &result)
  let rows = document.matches(
    #"^(\d{2} [A-Za-z]{3} \d{4}) Purchase ([.,\d]+)(?: ([.,\d]+))? ([.,\d]+) \d{2} [A-Za-z]{3} \d{4} [.,\d]+ \d{2} [A-Za-z]{3} \d{4} [.,\d]+ [.,\d]+ ([.,\d]+) [.,\d]+$"#
  )
  guard !rows.isEmpty,
    rows.count == document.matches(#"^\d{2} [A-Za-z]{3} \d{4} Purchase\b[^\n]*$"#).count
  else {
    throw PortfolioIOError.invalid("Mindestens eine Kaufzeile fehlt oder ist unvollständig.")
  }
  for row in rows {
    let units = row[3].isEmpty ? [] : try contractFee(row[3], currency: "USD")
    let amount = try contractValue(row[2])
    try reconcileContract(type: "BUY", gross: contractValue(row[4]), net: amount, fees: units)
    try appendImportTransaction(
      &result, context, type: "BUY", date: contractEnglishDate(row[1]),
      amount: amount, currency: "USD", shares: contractValue(row[5], precision: 8),
      securityID: security.id, units: units)
  }
  if !document.matches(#"(?i)^Dividends [.,\d]+ [^\n]+$"#).isEmpty {
    result.warnings.append(
      "Der Plan-Auszug enthält eine Dividendenübersicht. Importiert werden die ausgewiesenen Kaufbuchungen."
    )
  }
}
