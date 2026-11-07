import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func dabCostUnits(
  _ text: String, currency: String, securityCurrency: String, fx: DABFX?
) throws -> [TransactionUnit] {
  var units: [TransactionUnit] = []
  func add(_ type: String, _ moneyCurrency: String, _ raw: String) throws {
    let money = DABMoney(currency: moneyCurrency, amount: try dabAmount(raw))
    units.append(
      try dabUnit(type, money: money, target: currency, securityCurrency: securityCurrency, fx: fx))
  }
  let negative = dabFirst(text, #"^zu versteuern \(negativ\) "#) != nil
  let withheld =
    negative
    ? nil
    : dabFirst(text, #"^ausl.ndische Quellensteuer .* +([A-Z]{3}) +([0-9.,]+)-?$"#)
  let withheldAlternative = dabFirst(
    text, #"^abzgl\. Quellensteuer .* [A-Z]{3} ([0-9.,]+) ([A-Z]{3})$"#)
  if let withheld { try add("TAX", withheld[1], withheld[2]) }
  if let withheldAlternative { try add("TAX", withheldAlternative[2], withheldAlternative[1]) }
  if withheld == nil, withheldAlternative == nil, !negative,
    let creditable = dabFirst(
      text, #"^.*davon anrechenbare (?:US-)?Quellensteuer .* +([A-Z]{3}) +([0-9.,]+)-?$"#)
  {
    try add("TAX", creditable[1], creditable[2])
  }
  let taxes = ["Kapitalertrags(?:s)?teuer", "Solidarit.tszuschlag", "Kirchensteuer"]
  if !negative {
    for tax in taxes {
      let prefixed = dabMatches(text, "^(.*) \(tax) +([A-Z]{3}) +([0-9.,]+)-?$")
        .filter { !$0[1].hasPrefix("im laufenden Jahr einbehalten") }
      guard prefixed.count <= 1 else { throw dabInvalid("Steuerangabe ist mehrfach vorhanden.") }
      if let row = prefixed.first { try add("TAX", row[2], row[3]) }
      if let direct = try dabOptionalOne(text, "^\(tax) +([A-Z]{3}) +([0-9.,]+)-?$", "Steuerangabe")
      {
        try add("TAX", direct[1], direct[2])
      }
    }
  }
  for tax in taxes {
    if let row = dabFirst(
      text, "^abzgl\\. \(tax) [0-9.,]+ % von [0-9.,]+ [A-Z]{3} ([0-9.,]+) ([A-Z]{3})$")
    {
      try add("TAX", row[2], row[1])
    }
  }
  for tax in taxes {
    if let row = dabFirst(text, "^abzgl\\. \(tax) ([0-9.,]+) ([A-Z]{3})$") {
      try add("TAX", row[2], row[1])
    }
  }

  let fees = [
    #"^.* Registrierungsspesen"#, #"^.* Provision"#, #"^.* Handelsplatzentgelt"#,
    #"^.* Abwicklungskosten .*"#, #"^Verwahrart Girosammelverwahrung Geb.hr"#,
    #"^B.rse außerb.rslich Bezugspreis"#, #"^.* Fremde Spesen .*"#, #"^.* Transaktionsentgelt"#,
  ]
  for prefix in fees {
    if let row = try dabOptionalOne(text, prefix + #" +([A-Z]{3}) +([0-9.,]+)-$"#, "Gebühr") {
      try add("FEE", row[1], row[2])
    }
  }
  return units
}

func dabCheckTaxAmount(_ text: String, amount: Decimal, currency: String) throws {
  let label = #"(?:Kapitalertrags(?:s)?teuer|Solidarit.tszuschlag|Kirchensteuer)"#
  let rows = dabMatches(
    text,
    "^(?:Handelstag [^ ]+ +|Handelszeit [^ ]+ +|einbehaltene[r]? )?" + label
      + " +([A-Z]{3}) +([0-9.,]+)-?$"
  )
  .filter { !$0[0].hasPrefix("im laufenden Jahr einbehalten") }
  guard !rows.isEmpty else { return }
  guard rows.allSatisfy({ $0[1] == currency }),
    try rows.reduce(Decimal.zero, { $0 + (try dabAmount($1[2])) }) == amount
  else { throw dabInvalid("Steuerzeilen und Kontobuchung widersprechen sich.") }
}
