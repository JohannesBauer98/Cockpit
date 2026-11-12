import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on BisonPDFExtractor and BSDEXPDFExtractor (PP 0.90.0).
import Foundation
import PortfolioCore

enum CryptoStatementBank: String {
  case bison = "BISON"
  case bsdex = "BSDEX"

  static func identify(_ raw: String) -> Self? {
    if raw.contains("BISON"), raw.contains("EUWAX Aktiengesellschaft"),
      raw.contains("Info-Report") || raw.contains("Abrechnung Vorabpauschale")
    {
      return .bison
    }
    if raw.contains("Transaktionshistorie"), raw.contains("ID Typ Ausführung eingehender") {
      return .bsdex
    }
    return nil
  }
}

func parseCryptoStatementPDF(
  _ raw: String, bank: CryptoStatementBank, context: ImportContext
) -> ImportPreview {
  var result = ImportPreview(source: bank.rawValue)
  do {
    let document = StatementPDFText(raw)
    switch bank {
    case .bison: try parseBisonStatement(document, context: context, result: &result)
    case .bsdex: try parseBSDExStatement(document, context: context, result: &result)
    }
    guard !result.transactions.isEmpty else {
      throw cryptoStatementError("Keine Buchungszeile gefunden.")
    }
  } catch {
    result = ImportPreview(source: bank.rawValue)
    result.errors = ["\(bank.rawValue): \(error.localizedDescription)"]
  }
  return result
}

private struct CryptoStatementEntry {
  let type: String
  let date: String
  let amount: String
  var shares = "0"
  var ticker: String?
  var fee: String?
  var note: String?
}

private func cryptoStatementError(_ text: String) -> PortfolioIOError { .invalid(text) }

private func appendCryptoStatementEntries(
  _ entries: [CryptoStatementEntry], context: ImportContext, result: inout ImportPreview
) throws {
  for entry in entries {
    try Task.checkCancellation()
    let security = try entry.ticker.map {
      try resolveStatementCoin($0, context: context, result: &result)
    }
    let units = entry.fee.map { [TransactionUnit(type: "FEE", amount: $0, currency: "EUR")] } ?? []
    try appendImportTransaction(
      &result, context, type: entry.type, date: entry.date, amount: entry.amount,
      currency: "EUR", shares: entry.shares, securityID: security?.id, units: units,
      note: entry.note)
  }
}

func resolveStatementCoin(
  _ ticker: String, sourceName: String? = nil, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let coins = [
    "BTC": ("Bitcoin", "bitcoin"), "ETH": ("Ethereum", "ethereum"), "XRP": ("XRP", "ripple"),
  ]
  guard let (name, coinID) = coins[ticker] else {
    throw cryptoStatementError("Kryptowährung \(ticker) ist nicht eindeutig zugeordnet.")
  }
  let securities = context.existingSecurities + result.securities
  let matching = securities.filter {
    $0.ticker?.uppercased() == ticker || ($0.ticker == nil && ($0.name == name || $0.name == sourceName))
  }
  let eligible = matching.filter { $0.currency == "EUR" && $0.isin == nil && $0.wkn == nil }
  let active = eligible.filter { $0.retired != true }
  let candidates = active.isEmpty ? eligible : active
  guard candidates.count <= 1, matching.isEmpty || !candidates.isEmpty else {
    throw cryptoStatementError("Kryptowährung \(ticker) ist im Bestand nicht eindeutig.")
  }
  if let security = candidates.first { return security }
  let security = Security(
    id: UUID().uuidString.lowercased(), name: sourceName ?? name, currency: "EUR", ticker: ticker,
    feed: "COINGECKO", feedProperties: ["COINGECKOCOINID": coinID])
  result.securities.append(security)
  return security
}

private func parseBisonStatement(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  if document.text.contains("Abrechnung Vorabpauschale") {
    try parseBisonAdvanceTax(document, context: context, result: &result)
    return
  }
  // A page break can collapse the EUWAX legal notice onto one line.
  let footer =
    #"(?m)^EUWAX \+49 [^\n]+\n(?:[^\n]+\n){1,8}USt-ID: DE 175042226(?:\nVorläufiger Report)?\n"#
  let clean = document.text.replacingOccurrences(of: footer, with: "", options: .regularExpression)
  let lines = clean.components(separatedBy: "\n").filter { !$0.isEmpty }
  let date = #"\d{2}\.\d{2}\.\d{4} \d{2}:\d{2}"#
  let value = #"[.\d]+,\d{2}"#
  var trades: [CryptoStatementEntry] = []
  var rewards: [CryptoStatementEntry] = []
  var cash: [CryptoStatementEntry] = []
  for (index, line) in lines.enumerated() {
    if let row = regexFirst(
      line,
      #"^(Kauf|Verkauf|Gutschein|Staking Reward|Staking-Belohnung)\** ([A-Z0-9]{1,6}) ([.\d]+,\d+)$"#
    ) {
      guard lines.indices.contains(index + 1),
        let detail = regexFirst(
          lines[index + 1], "^(\(date)) \(value) €/([A-Z0-9]{1,6}) ([+-]) (\(value)) €$"),
        row[2] == detail[2], (row[1] == "Kauf") == (detail[3] == "-")
      else {
        throw cryptoStatementError(
          "Kryptobuchung ohne zugehörigen EUR-Betrag oder mit falschem Vorzeichen.")
      }
      let shares = try importNumber(row[3], locale: "de")
      let amount = try importNumber(detail[4], locale: "de", precision: 2)
      let isTrade = row[1] == "Kauf" || row[1] == "Verkauf"
      let type = row[1] == "Kauf" ? "BUY" : row[1] == "Verkauf" ? "SELL" : "DELIVERY_INBOUND"
      let entry = try CryptoStatementEntry(
        type: type, date: importDate(detail[1]), amount: amount, shares: shares,
        ticker: row[2], note: isTrade ? nil : row[1])
      if isTrade { trades.append(entry) } else { rewards.append(entry) }
    } else if line == "Einzahlung" || line == "Auszahlung" {
      let isDeposit = line == "Einzahlung"
      guard lines.indices.contains(index + 1),
        let detail = regexFirst(lines[index + 1], "^(\(date)) ([+-]) (\(value)) €$"),
        isDeposit == (detail[2] == "+")
      else { throw cryptoStatementError("Fiatbewegung ohne eindeutigen EUR-Betrag.") }
      cash.append(
        try CryptoStatementEntry(
          type: isDeposit ? "DEPOSIT" : "REMOVAL", date: importDate(detail[1]),
          amount: importNumber(detail[3], locale: "de", precision: 2)))
    } else if regexFirst(
      line,
      #"^(Kauf|Verkauf|Gutschein|Staking Reward|Staking-Belohnung)\** [A-Z][A-Z0-9./-]{0,11} "#)
      != nil
    {
      throw cryptoStatementError(
        "Kryptobuchung ist unvollständig oder enthält eine nicht unterstützte Kennung.")
    }
  }
  try appendCryptoStatementEntries(trades + rewards + cash, context: context, result: &result)
}

private func parseBisonAdvanceTax(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let name = try document.single(#"^Name (\S.*)$"#, label: "Wertpapiername")[1]
  let isin = try document.single(#"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, label: "ISIN")[1]
  let holding = try document.single(
    #"^Stück\n[A-Za-zäöüÄÖÜ]+ ([.\d]+,\d+) [.\d]+,\d{2} [.\d]+,\d{2}$"#,
    label: "Einzelne Vorabpauschalen-Position")[1]
  let printed = try document.single(
    #"^Aufgrund nachstehender Abrechnung buchen wir zu Ihren Lasten €([.\d]+,\d{2})$"#,
    label: "Steuerabbuchung")[1]
  let day = try document.single(
    #"^Tag des Zuflusses (\d{1,2} [A-Za-zäöüÄÖÜ]+ \d{4})$"#, label: "Zuflusstag")[1]
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "de_DE")
  formatter.timeZone = TimeZone(secondsFromGMT: 0)
  formatter.dateFormat = "d MMMM yyyy"
  formatter.isLenient = false
  guard let value = formatter.date(from: day),
    formatter.string(from: value) == day
      || "0" + formatter.string(from: value) == day
  else { throw cryptoStatementError("Zuflusstag ist ungültig.") }
  formatter.dateFormat = "yyyy-MM-dd"
  let amount = try importNumber(printed, locale: "de", precision: 2)
  let taxRows = document.matches(
    #"^(?:Kapitalertragssteuer|Solidaritätszuschlag|Kirchensteuer) \([.\d]+,\d+%\) \./\. €([.\d]+,\d{2})$"#
  )
  let taxTotal = try taxRows.reduce(Decimal.zero) {
    try $0 + decimalValue(importNumber($1[1], locale: "de", precision: 2))
  }
  guard taxTotal == decimalValue(amount), taxTotal > 0 else {
    throw cryptoStatementError("Steuerabbuchung stimmt nicht mit den Abzügen überein.")
  }
  let security = try importSecurity(&result, context, name: name, isin: isin, currency: "EUR")
  try appendImportTransaction(
    &result, context, type: "TAXES", date: importDate(formatter.string(from: value)),
    amount: amount, currency: "EUR", shares: importNumber(holding, locale: "de"),
    securityID: security.id)
}

private func parseBSDExStatement(
  _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
  let lines = document.text.components(separatedBy: "\n").filter { !$0.isEmpty }
  let prefix =
    #"^([a-f0-9-]{23,36}) (Kauf|Verkauf|Einzahlung|Auszahlung) (\d{2}\.\d{2}\.\d{4})(?: (\d{2}:\d{2}:\d{2}))? (.+)$"#
  let wrapped = #"^(?:([a-f0-9]{12}) )?(\d{2}:\d{2}:\d{2})(?: [^\n]+)?$"#
  let decimal = #"\d+(?:\.\d+)?"#
  let symbol = #"[A-Z0-9]{1,6}"#
  var ids = Set<UUID>()
  var buys: [CryptoStatementEntry] = []
  var sells: [CryptoStatementEntry] = []
  var cash: [CryptoStatementEntry] = []
  for (index, line) in lines.enumerated() {
    guard let row = regexFirst(line, prefix) else {
      if regexFirst(
        line,
        #"^[a-f0-9-]{23,36} (?:Kauf|Verkauf|Einzahlung|Auszahlung)\b|^[a-f0-9-]{23,36} [^\n]+ \d{2}\.\d{2}\.\d{4}\b"#
      ) != nil {
        throw cryptoStatementError("Unvollständige Transaktionszeile.")
      }
      continue
    }
    var id = row[1]
    var time = row[4]
    if time.isEmpty {
      guard lines.indices.contains(index + 1),
        let continuation = regexFirst(lines[index + 1], wrapped)
      else { throw cryptoStatementError("Ausführungszeit fehlt.") }
      id += continuation[1]
      time = continuation[2]
    }
    guard let transactionID = UUID(uuidString: id), ids.insert(transactionID).inserted else {
      throw cryptoStatementError("Transaktionskennung ist ungültig oder doppelt.")
    }
    let date = try importDate(row[3] + " " + time)
    if row[2] == "Kauf" || row[2] == "Verkauf" {
      let buy = row[2] == "Kauf"
      let layout =
        buy
        ? "^(\(decimal)) (\(symbol)) (\(decimal)) EUR (\(decimal)) EUR$"
        : "^(\(decimal)) EUR (\(decimal)) (\(symbol)) (\(decimal)) EUR$"
      guard let parts = regexFirst(row[5], layout) else {
        throw cryptoStatementError("Menge, Kaufpreis oder EUR-Gebühr fehlen.")
      }
      let fee = try importNumber(parts[4], locale: "en", precision: 2)
      let gross = try decimalValue(importNumber(parts[buy ? 3 : 1], locale: "en", precision: 2))
      let quantity = try decimalValue(importNumber(parts[buy ? 1 : 2], locale: "en", precision: 12))
      let net = gross + decimalValue(fee) * (buy ? 1 : -1)
      guard net > 0, gross > 0 else {
        throw cryptoStatementError("Zahlbetrag und Kurswert müssen positiv sein.")
      }
      let entry = CryptoStatementEntry(
        type: buy ? "BUY" : "SELL", date: date, amount: decimalString(net),
        shares: decimalString(rounded(quantity, scale: 8)), ticker: parts[buy ? 2 : 3], fee: fee)
      if buy { buys.append(entry) } else { sells.append(entry) }
    } else {
      guard let parts = regexFirst(row[5], "^(\(decimal)) EUR(?: [^\\n]+)?$") else {
        throw cryptoStatementError("Fiatbewegung ohne eindeutigen EUR-Betrag.")
      }
      cash.append(
        try CryptoStatementEntry(
          type: row[2] == "Einzahlung" ? "DEPOSIT" : "REMOVAL", date: date,
          amount: importNumber(parts[1], locale: "en", precision: 2)))
    }
  }
  let pages = document.matches(#"^Seite (\d+) / (\d+)$"#)
  if let expectedPages = pages.last.flatMap({ Int($0[2]) }), pages.count != expectedPages {
    result.warnings.append(
      "Die Seitenangabe deutet auf einen Ausschnitt der Transaktionshistorie hin.")
  }
  try appendCryptoStatementEntries(buys + sells + cash, context: context, result: &result)
}
