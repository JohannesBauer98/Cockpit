import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendMLPBankingCash(_ lines: [String], context: ImportContext, preview: inout ImportPreview) throws {
  let text = lines.joined(separator: "\n")
  let accounts = Set(regexMatches(text, #"^([A-Z]{3})-Konto Kontonummer (.+)$"#, options: .anchorsMatchLines)
    .map { Array($0[1...2]) })
  let issues = Set(regexMatches(text, #"^(?:.* )?Kontoauszug Nr\. (\d{1,2})/(\d{4})$"#, options: .anchorsMatchLines)
    .map { Array($0[1...2]) })
  guard accounts.count == 1, issues.count == 1, let account = accounts.first, let issue = issues.first else {
    throw mlpError("Kontonummer und Nummer des Kontoauszugs müssen eindeutig sein.")
  }
  let currency = account[0]
  let target = try mlpTarget(context, currency)
  let balancePattern = " Kontostand vom (\(mlpDay)) (\(mlpNumber)) ([SH])$"
  let opening = try mlpMatch(text, "^alter" + balancePattern, "Anfangssaldo")
  let closing = try mlpMatch(text, "^neuer" + balancePattern, "Endsaldo")
  let firstDate = try importDate(opening[1])
  let lastDate = try importDate(closing[1])
  guard firstDate < lastDate, closing[1].hasSuffix(issue[1]) else {
    throw mlpError("Zeitraum und Nummer des Kontoauszugs widersprechen sich.")
  }
  let linePrefix = #"^\d{2}\.\d{2}\. \d{2}\.\d{2}\. "#
  let rowPattern = "^(\\d{2}\\.\\d{2}\\.) (\\d{2}\\.\\d{2}\\.) (\\S+) .+ (\(mlpNumber)) ([SH])$"
  let starts = lines.indices.filter { regexFirst(lines[$0], linePrefix) != nil }
  var transfers: [(String, String, String, String)] = []
  var fees: [(String, String, String, String)] = []
  var securityPostings = 0
  var unidentifiedFees = 0
  var movement = Decimal.zero
  for (index, start) in starts.enumerated() {
    try Task.checkCancellation()
    let fields = try mlpMatch(lines[start], rowPattern, "Umsatzzeile")
    let date = try importDate(fields[2] + issue[1])
    _ = try importDate(fields[1] + issue[1])
    let amount = try mlpAmount(fields[4])
    guard amount > 0, date >= firstDate, date <= lastDate else {
      throw mlpError("Ein Umsatzdatum oder Betrag ist außerhalb des Kontoauszugs.")
    }
    let credit = fields[5] == "H"
    movement += credit ? amount : -amount
    switch fields[3] {
    case "LASTSCHRIFTEINR.":
      transfers.append((credit ? "DEPOSIT" : "REMOVAL", date, decimalString(amount), "Lastschrifteinr."))
    case "EFFEKTEN", "EFFEKTENGUTSCHRIFT":
      securityPostings += 1
    case "ENTGELT", "EINZUGSERMAECHTIGUNG", "GUTSCHRIFT":
      let end = index + 1 == starts.count ? lines.endIndex : starts[index + 1]
      let detail = lines[(start + 1)..<end].joined(separator: "\n")
      if let note = try mlpCashFeeNote(detail, creditLine: fields[3] == "GUTSCHRIFT") {
        fees.append((credit ? "FEES_REFUND" : "FEES", date, decimalString(amount), note))
      } else if fields[3] == "EINZUGSERMAECHTIGUNG", !credit,
                regexFirst(detail, #"(?m)\bDEPOTPREIS \d+$"#) != nil {
        // Older statements without a billing period leave the fee assignment ambiguous in the original parser.
        unidentifiedFees += 1
      } else {
        throw mlpError("Entgelt oder Gutschrift lässt sich keinem bekannten Abrechnungszeitraum zuordnen.")
      }
    default:
      throw mlpError("Unbekannter Kontoumsatz im Vermögensdepot.")
    }
  }
  for (type, date, amount, note) in transfers + fees {
    try appendImportTransaction(&preview, target, type: type, date: date, amount: amount, currency: currency, note: note)
  }
  if securityPostings > 0 {
    preview.warnings.append("\(securityPostings) Wertpapierumsätze benötigen die jeweilige Wertpapierabrechnung.")
  }
  if unidentifiedFees > 0 {
    preview.warnings.append("\(unidentifiedFees) Entgeltumsatz ohne Abrechnungszeitraum benötigt den zugehörigen Gebührenbeleg.")
  }
  let initial = try mlpAmount(opening[2]) * (opening[3] == "H" ? 1 : -1)
  let final = try mlpAmount(closing[2]) * (closing[3] == "H" ? 1 : -1)
  if initial + movement != final {
    preview.warnings.append("Die ausgewiesenen Umsätze erklären den Endsaldo nicht vollständig.")
  }
}

private func mlpCashFeeNote(_ detail: String, creditLine: Bool) throws -> String? {
  if creditLine {
    guard regexFirst(detail, #"\bERSTATTUNG VERTRIEBSFOLGEPROVISION\b"#) != nil else { return nil }
    let period = try mlpMatch(detail, #"^.*\b(Q[1-4]/\d{4})(?: .*)?$"#, "Zeitraum der Gebührenrückerstattung")
    return "Erstattung Vertriebsfolgeprovision " + period[1]
  }
  let label = "(DEPOTPREIS|DEPOTENTGELT|VERWALTUNGSENTGELT|VERMOEGENSDEPOT)"
  let labels = [
    "DEPOTPREIS": "Depotpreis", "DEPOTENTGELT": "Depotentgelt",
    "VERWALTUNGSENTGELT": "Verwaltungsentgeld", "VERMOEGENSDEPOT": "Vermögensdepot",
  ]
  if let direct = try mlpOptional(detail, "^.*\\b\(label) \\d+ (Q[1-4]/\\d{4})(?: .*)?$", "Entgeltzeitraum"),
     let note = labels[direct[1]] {
    return note + " " + direct[2]
  }
  if let legacy = try mlpOptional(detail, "^.*\\b\(label) (?:VERW\\.G\\. )?(\\d{4}) QUARTAL (I|II|III|IV)$", "Entgeltquartal"),
     let note = labels[legacy[1]], let quarter = ["I", "II", "III", "IV"].firstIndex(of: legacy[3]) {
    return note + " Q" + String(quarter + 1) + "/" + legacy[2]
  }
  return nil
}
