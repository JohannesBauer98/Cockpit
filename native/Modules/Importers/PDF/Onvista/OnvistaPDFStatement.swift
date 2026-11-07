import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 OnvistaPDFExtractor account cash statement grammar.
import Foundation
import PortfolioCore

func onvistaStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
  let currencies = Set(
    onvistaMatchingRows(text, "^([A-Z]{3}) - Verrechnungskonto: .*$").map { $0[1] }
      + onvistaMatchingRows(text, "^.* Customer Cash Account +([A-Z]{3})$").map { $0[1] })
  let years = Set(
    onvistaMatchingRows(text, "^(?:Kontoauszug|KONTOAUSZUG) Nr\\. ([0-9]{4}) / [0-9]+ .*$").map {
      $0[1]
    }
      + onvistaMatchingRows(
        text, "^(?:Kontoauszug|KONTOAUSZUG) Nr\\. [0-9]+ per [0-9]{2}\\.[0-9]{2}\\.([0-9]{4})$"
      ).map { $0[1] })
  guard currencies.count == 1, years.count == 1, let currency = currencies.first,
    let year = years.first
  else { throw PortfolioIOError.invalid("Onvista: Kontoauszugswährung/Jahr mehrdeutig") }
  let lines = text.components(separatedBy: "\n")
  var omitted = 0
  for i in lines.indices {
    guard regexFirst(lines[i], "^[0-9]{2}\\.[0-9]{2}\\. [0-9]{2}\\.[0-9]{2}\\. ") != nil else {
      continue
    }
    guard
      let row = regexFirst(
        lines[i], "^([0-9]{2}\\.[0-9]{2}\\.) [0-9]{2}\\.[0-9]{2}\\. .* ([0-9.,]+)([+-]?)$"),
      i + 1 < lines.count
    else { throw PortfolioIOError.invalid("Onvista: unbekannte Kontoauszugszeile") }
    let label = lines[i + 1]
    let negative = row[3] == "-"
    var type: String?
    var note: String?
    if let match = regexFirst(
      label, "^((?:Überweisung(?:seingang|ausgang) SEPA|Übertrag Referenzkonto)).*$"),
      !row[3].isEmpty
    {
      type = negative ? "REMOVAL" : "DEPOSIT"
      note = match[1]
    } else if let match = regexFirst(label, "^(Saldenübernahme|Überweisungseingang SEPA).*$"),
      row[3].isEmpty
    {
      type = "DEPOSIT"
      note = match[1]
    } else if regexFirst(label, "^(?:(?:Storno: )?Portogeb.hren|Erst\\. BGH-Urteil Sonstige)$")
      != nil, i + 2 < lines.count,
      let suffix = regexFirst(
        lines[i + 2], "^(?:Portogebuehren )?([0-9]{2}/[0-9]{2}|[0-9]\\. Quartal [0-9]{4})$")
    {
      type = negative ? "FEES" : "FEES_REFUND"
      note = label + " " + suffix[1]
    } else if label == "Geb. Back Office extern" {
      type = negative ? "FEES" : "FEES_REFUND"
      note = label
    } else if label == "Überziehungszinsen" {
      type = negative ? "INTEREST_CHARGE" : "INTEREST"
      note = label
    } else if [
      "Wertpapierkauf", "Wertpapierverkauf", "Zinsen/Dividenden", "Registrierung Namensaktie",
      "Umtausch/Bezug", "Erst. BGH-Urteil Aktien",
    ].contains(label) {
      omitted += 1
      continue
    }
    guard let type else {
      throw PortfolioIOError.invalid("Onvista: nicht zugeordnete Kontoauszugsbuchung: " + label)
    }
    let amount = try onvistaMoney(row[2])
    guard decimalValue(amount) > 0 else {
      throw PortfolioIOError.invalid("Onvista: Null-Kontoauszugsbuchung")
    }
    try appendImportTransaction(
      &result, context, type: type, date: try importDate(row[1] + year), amount: amount,
      currency: currency, note: note)
  }
  if omitted > 0 {
    result.warnings.append(
      "\(omitted) Wertpapier-/Ertragsabrechnungszeilen werden wie im Original nicht nochmals als Kontobuchungen importiert; separate Abrechnungen erforderlich."
    )
  }
}
