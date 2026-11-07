import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendTargobankCash(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
  let period = try targoMatch(text,
    "^F I N A N Z S T A T U S vom (\(targoDay)) - (\(targoDay))$", "Zeitraum des Finanzstatus")
  let start = try importDate(period[1]), end = try importDate(period[2])
  let currency = try targoMatch(text, "^Gesamtguthaben ([A-Z]{3}) \(targoNumber)$", "Währung des Finanzstatus")[1]
  guard currency == "EUR", start <= end else { throw targoError("Unbekannte Währung oder ungültiger Zeitraum.") }
  let target = try targoTarget(context, currency: currency)
  let lines = text.components(separatedBy: "\n")
  let current = lines.indices.filter { regexFirst(lines[$0], #"^ONLINE-KONTO \d+ EUR$"#) != nil }
  let savings = lines.indices.filter { regexFirst(lines[$0], #"^EUR TAGESGELDKONTO \d+ EUR$"#) != nil }
  guard current.count == 1, savings.count <= 1, savings.first.map({ $0 > current[0] }) != false else {
    throw targoError("Kontobereiche im Finanzstatus sind nicht eindeutig.")
  }
  guard let currentEnd = lines[current[0]...].firstIndex(where: {
    regexFirst($0, #"^Dieser Finanzstatus ist gleichzeitig Ihr Kontoauszug Nr\. \d+$"#) != nil
  }), savings.first.map({ $0 > currentEnd }) != false else { throw targoError("Ende des Online-Kontoauszugs fehlt.") }

  let datePrefix = #"^(\d{2}\.\d{2})\.? (?:MO|DI|MI|DO|FR|SA|SO) "#
  let rowPattern = datePrefix + "(.+) (\(targoNumber)) \(targoNumber)$"
  var rows: [(type: String, amount: String, date: String, note: String)] = []
  var separateSecurities = 0
  func scan(_ range: Range<Int>, isCurrent: Bool) throws {
    for index in range where regexFirst(lines[index], datePrefix) != nil {
      try Task.checkCancellation()
      let line = lines[index]
      if regexFirst(line, datePrefix + "(?:ANFANGSSALDO|ENDSALDO) ") != nil { continue }
      if isCurrent, regexFirst(line, datePrefix + "WERTPAPIERKAUF ") != nil {
        separateSecurities += 1
        continue
      }
      let fields = try targoMatch(line, rowPattern, "Kontoumsatz")
      let years = Set([String(start.prefix(4)), String(end.prefix(4))])
      let dates = try years.map { try importDate(fields[1] + "." + $0) }.filter { $0 >= start && $0 <= end }
      guard dates.count == 1 else { throw targoError("Datum eines Kontoumsatzes liegt außerhalb des eindeutigen Auszugszeitraums.") }
      let amount = try targoValue(fields[3])
      guard amount > 0 else { throw targoError("Kontoumsatz ohne Betrag.") }
      let note = fields[2], type: String
      if note.hasPrefix("INTERNE UMBUCHUNG HABEN ") { type = "DEPOSIT" }
      else if note.hasPrefix("INTERNE UMBUCHUNG SOLL ") { type = "REMOVAL" }
      else if note.hasPrefix("Grundgebühr ") { type = "FEES" }
      else { throw targoError("Richtung eines Kontoumsatzes ist nicht belegt.") }
      if isCurrent {
        rows.append((type, decimalString(amount), dates[0], note))
      } else {
        let skipped = ImportSkippedItem(reason: "Tagesgeldkonto ist vom Online-Kontoauszug getrennt",
          date: dates[0], amount: decimalString(amount), currency: currency, shares: "0")
        result.skippedItems = (result.skippedItems ?? []) + [skipped]
      }
    }
  }
  try scan((current[0] + 1)..<currentEnd, isCurrent: true)
  if let savingsStart = savings.first {
    try scan((savingsStart + 1)..<lines.endIndex, isCurrent: false)
  }
  if separateSecurities > 0 {
    result.warnings.append("\(separateSecurities) Wertpapierumsätze benötigen die jeweilige Wertpapierabrechnung.")
  }
  if !(result.skippedItems ?? []).isEmpty {
    result.warnings.append("Im Finanzstatus ausgewiesene Tagesgeldumsätze sind nicht dem Online-Konto zugeordnet.")
  }
  for group in [["DEPOSIT", "REMOVAL"], ["FEES"]] {
    for row in rows where group.contains(row.type) {
      try appendImportTransaction(&result, target, type: row.type, date: row.date, amount: row.amount,
                                  currency: currency, note: row.note)
    }
  }
}
