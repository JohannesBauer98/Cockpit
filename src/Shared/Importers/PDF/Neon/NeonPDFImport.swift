import ImportKit
// SPDX-License-Identifier: EPL-1.0
// simply3a daily statements based on NeonSwitzerlandAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

func isNeonDocument(_ raw: String) -> Bool {
  raw.contains("neon Switzerland AG")
    && raw.contains("Investment account simply3a: Daily statement")
}

func parseNeonPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let source = "neon Switzerland AG"
  var result = ImportPreview(source: source)
  do {
    let document = StatementPDFText(raw)
    let day = #"\d{2}\.\d{2}\.\d{4}"#
    let money = #"-?[\d']+\.\d{2}"#
    let currency = Set(document.matches(#"^Currency ([A-Z]{3})$"#).map { $0[1] })
    let accounts = Set(document.matches(#"^IBAN (CH[0-9 ]+)$"#).map { $0[1] })
    let titles = document.matches(
      "^Investment account simply3a: Daily statement nr\\. (\\d+) (\(day))$")
    let page = document.matches(#"^Page (\d+) / (\d+)$"#)
    guard currency == ["CHF"], accounts.count == 1,
      let title = titles.first, titles.allSatisfy({ $0 == title }),
      titles.count == document.matches(#"^Date Detail Value date Debit Credit Balance$"#).count,
      page.isEmpty && titles.count == 1
        || page.enumerated().allSatisfy({ index, row in
          Int(row[1]) == index + 1 && Int(row[2]) == titles.count
        }) && page.count == titles.count
    else {
      throw PortfolioIOError.invalid("CHF-Konto, Auszugsdatum oder Seitenfolge sind mehrdeutig.")
    }

    func amount(_ value: String, precision: Int = 2) throws -> Decimal {
      try decimalValue(importNumber(value, locale: "en", precision: precision))
    }
    let opening = try document.single("^Balance carried forward (\(money))$", label: "Anfangssaldo")
    let volume = try document.single(
      "^Transaction volume (\(money)) (\(money))$", label: "Umsatzsumme")
    let ending = try document.single("^New balance (\(money))$", label: "Endsaldo")
    let lines = document.text.components(separatedBy: "\n")
    let rowPattern =
      "^(\(day)) (Fund buy|Fund sell|Deposit|Management fee [0-9.]+%) (\(day)) (\(money)) (\(money))$"
    let fundPattern = #"^Secur\.Nr\. 1/0(\d{2},\d{3},\d{3}) Secur\. Cur CHF$"#
    var balance = try amount(opening[1])
    var debits = Decimal.zero
    var credits = Decimal.zero
    var carries = 0
    var deposits: [(String, String)] = []
    var fees: [(String, String, String?)] = []
    for (index, line) in lines.enumerated() {
      if let carry = regexFirst(line, "^Carried forward (\(money))$") {
        guard try balance == amount(carry[1]) else {
          throw PortfolioIOError.invalid("Seitenübertrag stimmt nicht.")
        }
        carries += 1
        continue
      }
      guard let row = regexFirst(line, rowPattern) else {
        if regexFirst(line, "^\(day) [^\\n]+$") != nil {
          throw PortfolioIOError.invalid("Unbekannte oder unvollständige Buchungszeile.")
        }
        continue
      }
      guard row[1] == title[2] else {
        throw PortfolioIOError.invalid("Buchungstag widerspricht dem Tagesauszug.")
      }
      _ = try importDate(row[3])
      let date = try importDate(row[1])
      let value = try amount(row[4])
      guard value > 0 else { throw PortfolioIOError.invalid("Buchungsbetrag muss positiv sein.") }
      let credit = row[2] == "Deposit" || row[2] == "Fund sell"
      if credit { credits += value } else { debits += value }
      balance += value * (credit ? 1 : -1)
      guard try balance == amount(row[5]) else {
        throw PortfolioIOError.invalid(
          "Gedruckter Zwischensaldo stimmt nicht mit der Buchung überein.")
      }
      if row[2] == "Deposit" {
        deposits.append((date, decimalString(value)))
      } else if row[2].hasPrefix("Management fee ") {
        let note =
          lines.indices.contains(index + 1)
          ? regexFirst(
            lines[index + 1], #"^Assessment from \d{2}\.\d{2}\.\d{2} - \d{2}\.\d{2}\.\d{2}$"#)?
            .first
          : nil
        fees.append((date, decimalString(value), note))
      } else {
        guard lines.indices.contains(index + 4), !lines[index + 1].isEmpty,
          let id = regexFirst(lines[index + 2], fundPattern),
          let quantity = regexFirst(lines[index + 3], #"^Unit ([.'\d]+)$"#),
          let rate = regexFirst(lines[index + 4], #"^Rate ([.'\d]+)$"#)
        else { throw PortfolioIOError.invalid("Name, Valor, Kurs oder Stückzahl des Fonds fehlt.") }
        let shares = try amount(quantity[1], precision: 8)
        let quote = try amount(rate[1], precision: 8)
        guard shares > 0, quote > 0, rounded(shares * quote) == value else {
          throw PortfolioIOError.invalid(
            "Fondskurs und Stückzahl widersprechen dem Buchungsbetrag.")
        }
        let code = id[1].replacingOccurrences(of: ",", with: "")
        let security = try contractSecurity(
          lines[index + 1], code: code, currency: "CHF",
          context: context, result: &result)
        try appendImportTransaction(
          &result, context, type: credit ? "SELL" : "BUY", date: date,
          amount: decimalString(value), currency: "CHF", shares: decimalString(shares),
          securityID: security.id)
      }
    }
    guard carries == titles.count - 1, try debits == amount(volume[1]),
      try credits == amount(volume[2]), try balance == amount(ending[1]),
      debits > 0 || credits > 0
    else {
      throw PortfolioIOError.invalid("Umsatzsumme, Seitenübertrag oder Endsaldo stimmt nicht.")
    }
    for (date, value) in deposits {
      try appendImportTransaction(
        &result, context, type: "DEPOSIT", date: date, amount: value, currency: "CHF")
    }
    for (date, value, note) in fees {
      try appendImportTransaction(
        &result, context, type: "FEES", date: date, amount: value, currency: "CHF", note: note)
    }
  } catch {
    result = ImportPreview(source: source)
    result.errors = ["\(source): \(error.localizedDescription)"]
  }
  return result
}
